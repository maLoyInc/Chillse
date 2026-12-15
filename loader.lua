-- Register budget: shared local helper table; no global helper pollution.
local _CHLHelpers = {}

--==================================================
-- CHLISEHUB V68 INTEGRATED A* AUTO DROP + COLLECT 5x5 + NONBLOCKING PNB
-- AUTO PLACE PLAYER-RELATIVE GRID + COLLECT NEAR PLAYER + INVENTORY AUDIT
-- WindUI | Grid 5x5 | Speed | Visual Effects
--==================================================

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local env = getgenv()

--==================================================
-- CHLISEHUB UI THEME | CLAUDE ORANGE GLOW
-- Presentation-only palette. Feature logic is intentionally unchanged.
--==================================================
local CHLISE_UI = {
    Background = Color3.fromRGB(8, 8, 8),       -- #080808: deep black
    Panel = Color3.fromRGB(15, 13, 12),         -- #0F0D0C
    Surface = Color3.fromRGB(27, 21, 17),       -- #1B1511
    GridIdle = Color3.fromRGB(31, 24, 20),      -- #1F1814
    GridCenter = Color3.fromRGB(83, 46, 29),    -- #532E1D
    GridSelected = Color3.fromRGB(224, 119, 63),-- #E0773F
    Orange = Color3.fromRGB(222, 116, 61),      -- #DE743D
    OrangeBright = Color3.fromRGB(255, 157, 91),-- #FF9D5B
    OrangeDeep = Color3.fromRGB(171, 76, 39),   -- #AB4C27
    Outline = Color3.fromRGB(119, 62, 38),      -- #773E26
    Text = Color3.fromRGB(255, 255, 255),       -- #FFFFFF
    Placeholder = Color3.fromRGB(255, 255, 255),
    ThemeName = "Chlise Claude Orange",
    ActiveTheme = "Dark",
}

-- WindUI's supported custom-theme contract is the eight color keys below.
-- Unsupported per-component keys were previously ignored by the library.
function _CHLHelpers.registerClaudeTheme(library)
    if type(library)~="table" or type(library.AddTheme)~="function"
        or type(library.SetTheme)~="function" then
        return false,"WindUI theme API unavailable"
    end
    local theme={
        Name=CHLISE_UI.ThemeName,
        Accent=CHLISE_UI.Orange,
        Background=CHLISE_UI.Background,
        Outline=CHLISE_UI.Outline,
        Text=CHLISE_UI.Text,
        Placeholder=CHLISE_UI.Placeholder,
        Button=CHLISE_UI.OrangeDeep,
        Icon=CHLISE_UI.OrangeBright,
    }
    local okRegister,registerError=pcall(function() library:AddTheme(theme) end)
    if not okRegister then return false,tostring(registerError) end
    local okSet,result=pcall(function() return library:SetTheme(CHLISE_UI.ThemeName) end)
    if not okSet then return false,tostring(result) end
    local active=type(result)=="table"
    if not active and type(library.GetCurrentTheme)=="function" then
        local okCurrent,current=pcall(function() return library:GetCurrentTheme() end)
        active=okCurrent and current==CHLISE_UI.ThemeName
    end
    if not active then return false,"WindUI did not confirm the selected theme" end
    CHLISE_UI.ActiveTheme=CHLISE_UI.ThemeName
    return true
end

-- Apply white bold typography to current and future WindUI text controls.
if type(env.ChliseHubTypographyConnections)=="table" then
    for _,connection in ipairs(env.ChliseHubTypographyConnections) do
        pcall(function() connection:Disconnect() end)
    end
end
env.ChliseHubTypographyConnections={}
function _CHLHelpers.applyClaudeTypography(root)
    if typeof(root)~="Instance" then return end
    local function styleText(instance)
        if instance:IsA("TextLabel") or instance:IsA("TextButton") or instance:IsA("TextBox") then
            pcall(function()
                instance.Font=Enum.Font.GothamBold
                instance.TextColor3=CHLISE_UI.Text
            end)
        end
    end
    styleText(root)
    for _,instance in ipairs(root:GetDescendants()) do styleText(instance) end
    local connection=root.DescendantAdded:Connect(styleText)
    table.insert(env.ChliseHubTypographyConnections,connection)
end

-- Firefly uses its native world feed and kinematic input.
if game.GameId==10774900720 then
local Engine=(function()
local Engine = {}
Engine.__index = Engine

function Engine.new(adapter, config)
    return setmetatable({a=adapter,config=config,flags={},running=false,status="Stopped",placed=0,broken=0,index=1,nextAt=0},Engine)
end

function Engine:stop(reason)
    self.running=false
    table.clear(self.flags)
    self.pending=nil
    self.collecting=false
    self.a.release()
    self.status=reason or "Stopped"
end

function Engine:set(name,on)
    self.flags[name]=on==true
    if not (self.flags.place or self.flags["break"] or self.flags.collect) then self:stop();return end
    if not self.running then
        local state=self.a.state()
        if not state then self:stop("World not ready");return end
        self.session=state
        self.index=1
        self.pending=nil
        self.nextAt=0
        self.running=true
    end
    self.status="Ready"
end

function Engine:advance(now)
    self.pending=nil
    self.index+=1
    if self.index>#self.config.grid then
        self.index=1
        self.collecting=self.flags.collect==true
    end
    self.nextAt=now+.05
end

function Engine:step(now)
    if not self.running then return end
    local a,c,s=self.a,self.config,self.session
    if not a.valid(s) then self:stop("Session changed — enable again");return end
    if a.blocked() then a.release();self.status="Paused: game menu";return end
    if now<self.nextAt then return end
    if self.collecting or (self.flags.collect and not self.flags.place and not self.flags["break"]) then
        self.collecting=true
        local result,reason=a.collectStep(s,now)
        self.status=reason or "Collect"
        if result=="error" then self:stop(reason or "Collect stopped");return end
        if result=="done" then self.collecting=false;self.nextAt=now+.4 end
        return
    end
    local state=a.state()
    if not state or math.abs(state.x-s.x)>0 or math.abs(state.y-s.y)>0 then
        self:stop("Position changed — enable again");return
    end
    if not a.usable(c.item) then self:stop("Choose a block from inventory");return end
    local offset=c.grid[self.index]
    if not offset then self.status="Select grid cells";self.nextAt=now+.3;return end
    local x,y=s.x+offset[1],s.y+offset[2]
    if not a.allowed(s,x,y,c.item) then self.status="Target blocked or out of range";self:advance(now);return end
    local tile=a.at(x,y,c.item)
    local pending=self.pending
    if pending then
        if pending.kind=="place" then
            if tile==c.item then
                self.placed+=1
                self.pending=nil
                self.status="Place confirmed"
                if not self.flags["break"] then self:advance(now) end
            elseif now-pending.since>2.5 then self:stop("Place not confirmed — check target") end
            return
        end
        if tile~=c.item then
            if tile==nil then self.broken+=1;self.status="Break confirmed" end
            self:advance(now)
            self.nextAt=now+.45
            return
        end
        if not self.flags["break"] then self:advance(now);return end
        if now-pending.since>6 then self:stop("Break not confirmed — check target");return end
    end
    if tile==c.item and self.flags["break"] then
        if not pending then pending={kind="break",since=now,hits=0};self.pending=pending end
        local ok,reason=a.punch(s,x,y,c.item,pending.hits>0)
        if not ok then self:stop(reason or "Punch refused");return end
        pending.hits+=1
        self.nextAt=now+math.max(.22,c.punchDelay or .22)
        self.status="Breaking"
    elseif tile==nil and self.flags.place then
        if a.count(c.item)<=0 then self.status="Waiting for blocks";self:advance(now);return end
        local ok,reason=a.place(s,x,y,c.item)
        if not ok then self:stop(reason or "Place refused");return end
        self.pending={kind="place",since=now}
        self.nextAt=now+math.max(.2,c.placeDelay or .2)
        self.status="Waiting for place confirmation"
    else
        self.status=tile and "Skipped other block" or "Waiting"
        self:advance(now)
    end
end

return Engine

end)()
local createAdapter=(function()
local function createAdapter()
    local player=game:GetService("Players").LocalPlayer
    local shared=game:GetService("ReplicatedStorage"):WaitForChild("Shared")
    local events=game.ReplicatedStorage:WaitForChild("Events")
    local cfg=require(shared.TileConfig)
    local math2=require(shared.TileMath)
    local tiles=require(shared.TileIndex)
    local inventory=require(shared.InventoryConfig)
    local atlas=require(shared.ItemAtlas)
    local permission=require(shared.PunchPrediction)
    local movement=require(shared.MovePrediction)
    local input=game:GetService("UserInputService")
    local gui=player:WaitForChild("PlayerGui")
    local a={tiles=tiles,cfg=cfg,atlas=atlas,inventory=inventory,receipts=0}
    local receiptConnection=events.ItemCollected.OnClientEvent:Connect(function()
        a.receipts+=1
    end)
    local axis,axisCharacter,trip
    local token={}
    local refused={}
    local layer=cfg.Layers.FOREGROUND

    function a.state()
        local character=player.Character
        local root=character and character:FindFirstChild("HumanoidRootPart")
        local epoch=character and character:GetAttribute("WorldEpoch")
        if not root or not epoch or not tiles.Ready() or not tiles.World() then return nil end
        local x,y=math2.WorldToGrid(root.Position)
        return {character=character,epoch=epoch,world=tiles.World(),worldName=character:GetAttribute("WorldName"),
            root=root,x=x,y=y,px=root.Position.X,py=root.Position.Y}
    end

    function a.valid(session)
        local s=a.state()
        return s~=nil and s.character==session.character and s.epoch==session.epoch and s.world==session.world
            and s.worldName==session.worldName
    end

    function a.blocked()
        return input:GetFocusedTextBox()~=nil or gui:GetAttribute("DialogOpen")==true
            or gui:GetAttribute("WorldMenuOpen")==true or gui:GetAttribute("FishingReel")==true
    end

    function a.item(id) return type(id)=="number" and cfg.GetItem(id) or nil end
    function a.usable(id)
        local item=a.item(id)
        local sprite=atlas[id]
        local category=sprite and inventory.Category(sprite)
        return item~=nil and (category=="Block" or category=="Background")
            and item.actionType~=3 and item.actionType~=2
    end
    function a.count(id) return inventory.Count(player,id) end
    function a.itemLayer(id) return cfg.GetPlacementLayer(id) or layer end
    function a.at(x,y,id)
        local tile=tiles.At(id and a.itemLayer(id) or layer,x,y)
        return tile and tile:GetAttribute("ItemId") or nil
    end
    function a.allowed(s,x,y,id)
        if not a.valid(s) or a.blocked() or not a.usable(id) or not math2.IsInsideWorld(x,y) then return false end
        local root=s.character:FindFirstChild("HumanoidRootPart")
        return root~=nil and math2.IsInPlacementRange(root.Position,x,y)
            and permission.MayBuild(s.world,x,y)==true
            and not (x==s.x and y==s.y)
    end
    function a.place(s,x,y,id)
        if not a.allowed(s,x,y,id) or a.at(x,y,id)~=nil or a.count(id)<=0 then return false,"Place target unavailable" end
        events.PlaceTile:FireServer(x,y,a.itemLayer(id),id,s.epoch)
        return true
    end
    function a.punch(s,x,y,id,again)
        if not a.allowed(s,x,y,id) or a.at(x,y,id)~=id then return false,"Break target unavailable" end
        events.PunchTile:FireServer(x,y,a.itemLayer(id),s.epoch,true,again==true,false)
        return true
    end

    local function clearAxis()
        if axis then axis[token]=nil end
    end
    function a.release()
        clearAxis()
        trip=nil
    end
    local function bindAxis(character)
        if axisCharacter==character and axis then return true end
        clearAxis();axis=nil;axisCharacter=nil
        local current=movement.Current
        local controller=character:FindFirstChild("Kinematic2DController")
        if not current or current.character~=character or not controller then return false end
        for _,reader in debug.getupvalues(current.Step) do
            if type(reader)=="function" and getfenv(reader).script==controller then
                for _,fn in debug.getupvalues(reader) do
                    if type(fn)=="function" and debug.info(fn,"n")=="heldAxis" then
                        local held=debug.getupvalue(fn,1)
                        if type(held)=="table" then axis=held;axisCharacter=character;return true end
                    end
                end
            end
        end
        return false
    end
    local function safeCorridor(s,goalX)
        local current=a.state()
        if not current or current.y~=s.y or math.abs(current.py-s.py)>.8 then return false end
        local gx=math.floor((goalX+cfg.TILE_SIZE_X/2)/cfg.TILE_SIZE_X)
        for x=math.min(current.x,gx),math.max(current.x,gx) do
            if not math2.IsInsideWorld(x,s.y) or a.at(x,s.y) or a.at(x,s.y+1) then return false end
            local support=a.item(a.at(x,s.y-1))
            if not support or not support.solid or support.actionType~=17 then return false end
        end
        return true
    end
    local function pickupCandidate(s,now)
        local nearest,distance
        for uid,pile in tiles.Piles() do
            local pos=pile.Position
            local id=pile:GetAttribute("ItemId")
            local available=(refused[uid] or 0)<now
            if pile.alive and available and typeof(pos)=="Vector3" and type(id)=="number" and id>0
                and math.abs(pos.X-s.px)<=cfg.TILE_SIZE_X*2 and math.abs(pos.Y-s.py)<=1.6
                and inventory.Room(player,id)>0 and safeCorridor(s,pos.X) then
                local d=math.abs(pos.X-s.px)
                if not distance or d<distance then nearest={uid=uid,pile=pile,x=pos.X};distance=d end
            end
        end
        return nearest
    end
    function a.collectStep(s,now)
        if not a.valid(s) or a.blocked() then a.release();return "error","Collect session interrupted" end
        if not bindAxis(s.character) then return "error","Native movement binding unavailable" end
        for key,value in axis do
            if key~=token and type(value)=="number" and value~=0 then a.release();return "error","Manual movement — collect stopped" end
        end
        if not trip then
            local target=pickupCandidate(s,now)
            if not target then clearAxis();return "done","No reachable loot" end
            trip={target=target,since=now,stage="out",pulseAt=now,receipts=a.receipts}
        end
        local t=trip
        if now-t.since>8 then a.release();return "error","Collect timed out — check position" end
        local root=s.character:FindFirstChild("HumanoidRootPart")
        if not root then a.release();return "error","Character unavailable" end
        local target=t.target
        local removed=tiles.Piles()[target.uid]~=target.pile or not target.pile.alive
        if t.stage=="out" and (removed or (t.waitSince and now-t.waitSince>.65)) then
            refused[target.uid]=now+8
            t.stage="home";t.waitSince=nil;clearAxis()
        end
        local goal=t.stage=="home" and s.px or target.x
        if not safeCorridor(s,goal) then a.release();return "error","Collect path changed" end
        local delta=goal-root.Position.X
        if math.abs(delta)<.4 then
            clearAxis()
            if t.stage=="home" then
                trip=nil
                return "done",a.receipts>t.receipts and "Pickup confirmed" or "Returned — pickup not confirmed"
            end
            t.waitSince=t.waitSince or now
        elseif now>=t.pulseAt then
            axis[token]=delta>0 and 1 or -1
            t.releaseAt=now+.055
            t.pulseAt=now+.20
        elseif t.releaseAt and now>=t.releaseAt then clearAxis() end
        return "moving",t.stage=="home" and "Returning to PNB" or "Collecting nearby loot"
    end
    function a.dispose() a.release();receiptConnection:Disconnect();table.clear(refused) end
    return a
end
return createAdapter

end)()
local Config=(function()
local Config={}
function Config.clean(raw)
    raw=type(raw)=="table" and raw or {}
    local function number(value,fallback,low,high)
        return type(value)=="number" and value==value and value~=math.huge and value~=-math.huge
            and math.clamp(value,low,high) or fallback
    end
    local grid,seen={},{}
    if type(raw.grid)=="table" then
        for _,cell in ipairs(raw.grid) do
            if type(cell)=="table" and type(cell[1])=="number" and type(cell[2])=="number" then
                local x,y=cell[1],cell[2]
                local key=tostring(x)..":"..tostring(y)
                if x==math.floor(x) and y==math.floor(y) and math.abs(x)<=2 and math.abs(y)<=2
                    and (x~=0 or y~=0) and not seen[key] then
                    seen[key]=true;table.insert(grid,{x,y})
                end
            end
            if #grid>=24 then break end
        end
    end
    if raw.grid==nil then grid={{-1,0}} end
    return {schema=1,item=math.floor(number(raw.item,2,1,1000000)),grid=grid,
        placeDelay=number(raw.placeDelay,.2,.2,2),punchDelay=number(raw.punchDelay,.22,.22,2),
        language=raw.language=="en" and "en" or "id",minimized=raw.minimized~=false}
end
function Config.path(universe,user,world,premium)
    local encoded=tostring(world):gsub("[^%w-]",function(char) return string.format("_%02x",string.byte(char)) end)
    return string.format("ChliseHub/firefly_%s_%s_%s_%s.json",tostring(universe),tostring(user),encoded,premium and "premium" or "free")
end
return Config

end)()
local startFirefly=(function()
local function startFirefly(env,premium,Engine,createAdapter,Config)
    local previous=env.ChliseHubFirefly
    if previous and previous.destroy then previous.destroy() end
    local a=createAdapter()
    local player=game:GetService("Players").LocalPlayer
    local http=game:GetService("HttpService")
    local worldName=player.Character and player.Character:GetAttribute("WorldName") or "LOBBY"
    local path=Config.path(game.GameId,player.UserId,worldName,premium)
    local config=Config.clean()
    pcall(function() if isfile(path) then config=Config.clean(http:JSONDecode(readfile(path))) end end)
    local engine=Engine.new(a,config)
    local disposed=false
    local connections={}
    local controller={engine=engine,adapter=a,config=config,build="20261211-free-release-unpaused-stock-sync-205"}
    env.ChliseHubFirefly=controller
    env.ChliseHubDisplayVersion="v.1.2.1"
    local function save()
        local ok,err=pcall(function()
            if not isfolder("ChliseHub") then makefolder("ChliseHub") end
            writefile(path,http:JSONEncode(config))
        end)
        if not ok then warn("[Firefly] Config save:",err) end
        return ok
    end
    local dictionary={
        profile={"Profil","Profile"},settings={"Pengaturan","Settings"},position={"Posisi","Position"},
        account={"Akun","Account"},game={"Game","Game"},scope={"Fitur Firefly","Firefly features"},
        scopeDesc={"PNB + Collect. Farm, Rotasi dan Surgery belum tersedia di game ini.","PNB + Collect. Farm, Rotation and Surgery are not available in this game yet."},
        item={"Block","Block"},refresh={"Segarkan inventory","Refresh inventory"},selected={"Gunakan item yang dipilih di game","Use item selected in game"},
        grid={"Target grid 5x5","5x5 target grid"},gridDesc={"Relatif posisi saat ON. X kanan, Y atas. Tengah dikecualikan.","Relative to position when enabled. X right, Y up. Center excluded."},
        placeDelay={"Jeda Place (ms)","Place delay (ms)"},punchDelay={"Jeda Break (ms)","Break delay (ms)"},
        collect={"Auto Collect","Auto Collect"},collectDesc={"Pickup native, koridor datar maksimal 2 tile. Kembali ke titik PNB. Pickup bawaan game tetap aktif saat OFF.","Native pickup on a flat corridor within 2 tiles, then return to PNB. The game's own pickup remains active when OFF."},
        stop={"Hentikan semua","Stop all"},status={"Status","Status"},coords={"Koordinat","Coordinates"},
        language={"Bahasa","Language"},minimized={"Mulai diminimalkan","Start minimized"},
        reload={"Muat ulang UI dan config world","Reload UI and world config"},
        reloadDesc={"Gunakan setelah ganti world. Semua toggle mulai OFF.","Use after changing worlds. All toggles start OFF."},
    }
    local texts={}
    local function tr(key)
        local pair=dictionary[key]
        return pair and pair[config.language=="en" and 2 or 1] or key
    end
    local function label(control,key,desc)
        table.insert(texts,{control=control,key=key,desc=desc})
        return control
    end
    local function stop(reason) engine:stop(reason) end
    local ui=assert(loadstring(game:HttpGet("https://chlisehub.raznar.uk/ui.lua?ui=20261125-section-design-61")))()
    local fireflyThemeReady=_CHLHelpers.registerClaudeTheme(ui)
    local window=ui:CreateWindow({
        Title="ChliseHub",
        Premium=premium,
        Theme=fireflyThemeReady and CHLISE_UI.ThemeName or "Dark",
    })
    pcall(function()
        window:EditOpenButton({
            Title="CH",
            Icon="grid-3x3",
            CornerRadius=UDim.new(1, 0),
            StrokeThickness=2,
            Color=ColorSequence.new(CHLISE_UI.OrangeDeep, CHLISE_UI.OrangeBright),
            OnlyMobile=false,
            Enabled=true,
            Draggable=true,
        })
    end)
    -- Native input/heartbeat callbacks run at game identity; keep their UI in PlayerGui.
    window.Gui.Parent=player:WaitForChild("PlayerGui")
    _CHLHelpers.applyClaudeTypography(window.Gui)
    _CHLHelpers.applyClaudeTypography(ui.ScreenGui)
    _CHLHelpers.applyClaudeTypography(ui.DropdownGui)
    _CHLHelpers.applyClaudeTypography(ui.NotificationGui)
    controller.window=window
    env.ChliseHubWindow=window
    function controller.destroy()
        if disposed then return end
        disposed=true
        stop("Closed")
        a.dispose()
        for _,connection in connections do connection:Disconnect() end
        table.clear(connections)
        if env.ChliseHubFirefly==controller then env.ChliseHubFirefly=nil end
        if env.ChliseHubWindow==window then env.ChliseHubWindow=nil end
        window:Destroy()
    end
    window:OnClose(controller.destroy)
    table.insert(connections,window.Gui.Destroying:Connect(controller.destroy))
    local profile=window:Tab({Title="Profile"}):Section({Title=tr("profile")})
    window.Tabs.Profile.Row.LayoutOrder=0
    label(profile:Paragraph({Title=tr("account"),Desc=player.DisplayName.." (@"..player.Name..") | "..(premium and "Premium" or "Free")}),"account")
    label(profile:Paragraph({Title=tr("game"),Desc="FireflyTopia | "..tostring(worldName)}),"game")
    label(profile:Paragraph({Title=tr("scope"),Desc=tr("scopeDesc")}),"scope","scopeDesc")
    local section=window:Tab({Title="PNB"}):Section({Title="PNB"})
    local status=label(section:Paragraph({Title=tr("status"),Desc="OFF"}),"status")
    local names,itemIds={},{}
    local function inventoryOptions()
        table.clear(names);table.clear(itemIds)
        for name,count in player:GetAttributes() do
            local id=tonumber(name:match("^Inventory_(%d+)$"))
            if id and type(count)=="number" and count>0 and a.usable(id) then
                local text=string.format("%s [%d]",a.item(id).name or "Block",id)
                table.insert(names,text);itemIds[text]=id
            end
        end
        table.sort(names)
        return names
    end
    inventoryOptions()
    local function currentItemName()
        for name,id in itemIds do if id==config.item then return name end end
        return "—"
    end
    local itemControl=label(section:Dropdown({Title=tr("item"),Values=names,Value=currentItemName(),Callback=function(value)
        if itemIds[value] then stop("Item changed");config.item=itemIds[value];save() end
    end}),"item")
    label(section:Button({Title=tr("refresh"),Callback=function()
        inventoryOptions();itemControl:Refresh(names);itemControl:Select(currentItemName())
    end}),"refresh")
    label(section:Button({Title=tr("selected"),Callback=function()
        local id=player.PlayerGui:GetAttribute("SelectedItem")
        if a.usable(id) then stop("Item changed");config.item=id;inventoryOptions();itemControl:Refresh(names);itemControl:Select(currentItemName());save()
        else status:SetDesc("Choose a placeable block in the game first") end
    end}),"selected")
    local gridNames,gridCells={},{}
    for y=2,-2,-1 do for x=-2,2 do if x~=0 or y~=0 then
        local name=string.format("(%+d, %+d)",x,y)
        table.insert(gridNames,name);gridCells[name]={x,y}
    end end end
    local selectedCells={}
    for _,cell in config.grid do table.insert(selectedCells,string.format("(%+d, %+d)",cell[1],cell[2])) end
    label(section:Dropdown({Title=tr("grid"),Desc=tr("gridDesc"),Multi=true,Values=gridNames,Value=selectedCells,Callback=function(values)
        stop("Grid changed")
        local grid={}
        for _,value in values do if gridCells[value] then table.insert(grid,table.clone(gridCells[value])) end end
        config.grid=grid;save()
    end}),"grid","gridDesc")
    for _,entry in {{"placeDelay",200},{"punchDelay",220}} do
        local key,min=entry[1],entry[2]
        label(section:Slider({Title=tr(key),Step=10,Value={Min=min,Max=2000,Default=math.round(config[key]*1000)},Callback=function(value)
            config[key]=math.clamp(value/1000,min/1000,2);save()
        end}),key)
    end
    local toggles={}
    for _,entry in {{"place","Auto Place"},{"break","Auto Break"},{"collect",tr("collect")}} do
        local key=entry[1]
        local control=section:Toggle({Title=entry[2],Desc=key=="collect" and tr("collectDesc") or "",Value=false,Callback=function(value)
            engine:set(key,value)
        end})
        toggles[key]=control
        if key=="collect" then label(control,"collect","collectDesc") end
    end
    label(section:Button({Title=tr("stop"),Callback=function() stop("Stopped") end}),"stop")
    local pos=window:Tab({Title="Position"}):Section({Title=tr("position")})
    local coordinates=label(pos:Paragraph({Title=tr("coords"),Desc="..."}),"coords")
    local settings=window:Tab({Title="Settings"}):Section({Title=tr("settings")})
    label(settings:Dropdown({Title=tr("language"),Values={"Indonesia","English"},Value=config.language=="en" and "English" or "Indonesia",Callback=function(value)
        config.language=value=="English" and "en" or "id";save()
        for _,entry in texts do entry.control:SetTitle(tr(entry.key));if entry.desc then entry.control:SetDesc(tr(entry.desc)) end end
    end}),"language")
    label(settings:Toggle({Title=tr("minimized"),Value=config.minimized,Callback=function(value) config.minimized=value;save() end}),"minimized")
    label(settings:Button({Title=tr("reload"),Desc=tr("reloadDesc"),Callback=function()
        controller.destroy()
        task.defer(function() startFirefly(env,premium,Engine,createAdapter,Config) end)
    end}),"reload","reloadDesc")
    local lastTick,lastStatus=0,0
    table.insert(connections,game:GetService("RunService").Heartbeat:Connect(function()
        if disposed then return end
        local now=os.clock()
        if now-lastTick>=.035 then
            lastTick=now
            local ok,err=pcall(engine.step,engine,now)
            if not ok then stop("Runtime error");warn("[Firefly]",err) end
        end
        if now-lastStatus>=.3 then
            lastStatus=now
            local s=a.state()
            if s and s.worldName~=worldName then stop("World changed — reload world config") end
            status:SetDesc(string.format("%s | Place %d | Break %d | %s: %d",engine.status,engine.placed,engine.broken,tostring(config.item),a.count(config.item)))
            coordinates:SetDesc(s and string.format("%s | X %d / Y %d",s.worldName,s.x,s.y) or "World not ready")
            for key,control in toggles do control:Set(engine.flags[key]==true,false) end
        end
    end))
    controller.controls={toggles=toggles,item=itemControl,status=status}
    if config.minimized then window:Close() end
    print("[Firefly] PNB + Collect ready |",worldName,"|",premium and "Premium" or "Free")
    return controller
end
return startFirefly

end)()
local ok,err=pcall(startFirefly,env,true,Engine,createAdapter,Config)
if not ok then
 local runtime=env.ChliseHubFirefly
 if runtime and runtime.destroy then pcall(runtime.destroy) end
 warn('[Firefly] Startup:',err)
end
return
end

-- v1.0.144 HITCH MONITOR: logs any frame gap >0.35 s with the last
-- script operation that started before it, to locate Delta freezes.
-- premium.4 MOVEMENT LOCK: one registry for the single movement owner
-- (Farm touch hook / Auto Drop+Builder input). Every owner registers a
-- name and a release function so a stuck owner can be freed on purpose
-- (CH RETURN after a kick) instead of "movement busy" forever.
env.ChliseHubMove = env.ChliseHubMove or {}
do
    local M = env.ChliseHubMove
    M.names = setmetatable({}, {__mode = "k"})
    M.releasers = setmetatable({}, {__mode = "k"})
    function M.claim(token, name, releaser)
        env.ChliseHubMovementOwner = token
        M.names[token] = name
        M.releasers[token] = releaser
        M.since = os.clock()
        if M.lastLogged ~= name then
            M.lastLogged = name
            print("[MOVE] owner ->", name)
        end
    end
    function M.who()
        local t = env.ChliseHubMovementOwner
        if not t then return nil end
        return M.names[t] or "unknown", os.clock() - (M.since or os.clock())
    end
    function M.busyText()
        local name, held = M.who()
        if not name then return "movement busy" end
        return string.format("movement busy (%s %.0fs)", name, held)
    end
    function M.forceRelease(reason)
        local t = env.ChliseHubMovementOwner
        if not t then return false end
        local name = M.names[t] or "unknown"
        local fn = M.releasers[t]
        if type(fn) == "function" then pcall(fn) end
        if env.ChliseHubMovementOwner == t then env.ChliseHubMovementOwner = nil end
        M.lastLogged = nil
        print("[MOVE] force release", name, "| by", tostring(reason))
        return true
    end
end
 function _CHLHelpers.hitchMark(name)
    env.ChliseHubLastOp=name;env.ChliseHubLastOpAt=os.clock()
end
do
    if env.ChliseHubHitchConn then pcall(function() env.ChliseHubHitchConn:Disconnect() end) end
    local lastPrint=0
    env.ChliseHubHitchConn=RunService.Heartbeat:Connect(function(dt)
        if dt>0.35 and env.ChliseHubHitchLog~=false and os.clock()-lastPrint>1 then
            lastPrint=os.clock()
            print(string.format("[HITCH] frame %.2fs | last op %s (%.2fs ago)",dt,
                tostring(env.ChliseHubLastOp or "-"),os.clock()-(env.ChliseHubLastOpAt or os.clock())))
        end
    end)
end
-- Quiet console by default. Frequent Place/Break/Collect/Harvest logs
-- can produce thousands of Output entries per second and hurt client FPS.
-- Errors still use warn(); enable diagnostics with
-- getgenv().ChliseHubDebugLogs = true BEFORE loading this script.
local print = (function(nativePrint)
    local quietPrefixes={
        "[BREAK ", "[AUTO BREAK BROKE]", "[AUTO BREAK] out of range",
        "[PLACE OBSERVED]", "[PLACE SKIP DROP]",
        "[COLLECT ", "[INV V51]", "[PNB V66 PHASE]",
        "[AUTO FARM HARVEST ORDER]", "[AUTO FARM MOVING HARVEST]",
        "[AUTO FARM MOVING PLANT]", "[AUTO FARM SEED]",
        "[AUTO FARM CONTINUOUS]", "[AUTO FARM HARVEST FULL ROW]"
    }
    return function(first,...)
        if env.ChliseHubDebugLogs==true then
            return nativePrint(first,...)
        end
        if type(first)=="string" then
            for index=1,#quietPrefixes do
                local prefix=quietPrefixes[index]
                if string.sub(first,1,#prefix)==prefix then return end
            end
        end
        return nativePrint(first,...)
    end
end)(print)

-- v1.0.0 UI release; underlying game recovery retains V68 identifiers.
-- Guard the entire async startup so two executions cannot create competing
-- WindUI windows or invalidate each other's Auto Farm generation.
do
    local version = "v.1.2.1-free"
    local build = "20261208-growblox-free-block-drop-backup-189"
    local previous = env.ChliseHubBootGuard
    local now = os.clock()
    local isDuplicate = false
    if type(previous) == "table" and previous.version == version and previous.build == build then
        if (previous.state == "waiting" and now-(previous.waitAlive or 0)<3)
            or (previous.state == "loading" and now-(previous.started or 0)<45) then
            isDuplicate = true
        elseif previous.state == "ready" then
            local ok, visible = pcall(function()
                local wnd=previous.window
                local frame=wnd and wnd.UIElements and wnd.UIElements.Main
                return frame ~= nil and frame.Parent ~= nil
            end)
            isDuplicate = ok and visible
        end
    end
    if isDuplicate then
        print("[CHLISEHUB]",version,"Already loaded/initializing; duplicate execution skipped")
        return
    end
    env.ChliseHubBootGuard = {version=version,build=build,state="loading",started=now}
    env.ChliseHubDisplayVersion = version
    print("[CHLISEHUB]",version,"Single-instance boot started",build)
    local staleSpoof=env.ChliseHubNameSpoof
    if type(staleSpoof)=="table" and type(staleSpoof.stop)=="function" then
        local ok=pcall(staleSpoof.stop)
        env.ChliseHubNameSpoof=nil
        print("[CHLISEHUB] previous Visual Spoof session unhooked",ok)
    end
end

--==================================================
-- V67 STEP-BY-STEP NOTIFICATIONS
-- This independent ScreenGui also works when WindUI fails.
--==================================================
local notifyGui = playerGui:FindFirstChild("ChliseHubV67Status")
if notifyGui then notifyGui:Destroy() end
notifyGui = Instance.new("ScreenGui")
notifyGui.Name = "ChliseHubV67Status"
notifyGui.ResetOnSpawn = false
notifyGui.IgnoreGuiInset = true
notifyGui.DisplayOrder = 100001
notifyGui.Parent = playerGui

local statusPanel = Instance.new("Frame")
statusPanel.Name = "Status"
statusPanel.AnchorPoint = Vector2.new(1, 0)
statusPanel.Position = UDim2.new(1, -10, 0, 45)
statusPanel.Size = UDim2.fromOffset(250, 46)
statusPanel.BackgroundColor3 = CHLISE_UI.Panel
statusPanel.BackgroundTransparency = 0.12
statusPanel.Parent = notifyGui
Instance.new("UICorner", statusPanel).CornerRadius = UDim.new(0, 10)
local statusStroke = Instance.new("UIStroke")
statusStroke.Color = CHLISE_UI.Orange
statusStroke.Thickness = 1.2
statusStroke.Transparency = 0.2
statusStroke.Parent = statusPanel
local statusText = Instance.new("TextLabel")
statusText.BackgroundTransparency = 1
statusText.Size = UDim2.new(1, -12, 1, -8)
statusText.Position = UDim2.fromOffset(6, 4)
statusText.Font = Enum.Font.GothamBold
statusText.TextSize = 12
statusText.TextColor3 = CHLISE_UI.Text
statusText.TextWrapped = true
statusText.Text = "ChliseHub "..env.ChliseHubDisplayVersion.." | Memulai..."
statusText.Parent = statusPanel

local StarterGui = game:GetService("StarterGui")
local notifyCounter = 0
 function _CHLHelpers.notifyStep(label, ok, detail)
    notifyCounter += 1
    local prefix = ok and "BERHASIL" or "BELUM SIAP"
    local msg = string.format("%02d. %s: %s", notifyCounter, label, prefix)
    if detail then msg = msg .. " (" .. tostring(detail) .. ")" end
    print("[V67 CHECK]", msg)
    if not ok then warn("[V67 CHECK]", msg) end
    statusText.Text = msg
    if env.ChliseHubNotify then
        env.ChliseHubNotify("Startup "..env.ChliseHubDisplayVersion,msg,ok and "ok" or "error",4)
    else
        pcall(function()
            StarterGui:SetCore("SendNotification", {
                Title = "ChliseHub "..env.ChliseHubDisplayVersion.." | " .. prefix,
                Text = msg,
                Duration = 5,
            })
        end)
    end
    task.wait(0.18)
end
_CHLHelpers.notifyStep("ScreenGui mobile", true)

-- Keep the status indicator visible during startup, then hide it
-- after WindUI is confirmed ready.
 function _CHLHelpers.hideStartupStatus()
    task.delay(6, function()
        if notifyGui and notifyGui.Parent then notifyGui:Destroy() end
    end)
end

--==================================================
-- SETTINGS
--==================================================

local CHECK_DELAY = 0.06
local VERIFY_TIMEOUT = 0.65
local MAX_RANGE = 2.5

local placeMs = 140
local visualEnabled = true
local collectEnabled = false -- independent collect toggle
local dropPause = false -- V68 shared pause; preserves all three toggle states
local guardPaused = false -- Security tab pauses activity without changing toggles
local breakRunning = false -- forward declaration shared with Place scheduler
-- V64: independent toggles. Place and Break share ONLY a phase gate.
-- Collect never waits for, nor pauses, Break.
local pnbPhase = "PLACE"
 function _CHLHelpers.setPNBPhase(phase, why)
    if pnbPhase == phase then return end
    pnbPhase = phase
    print("[PNB V66 PHASE]", phase, why or "")
end

-- Stop previous instance
env.ChliseHubGridStop = true
env.ChliseHubGridToken =
    (env.ChliseHubGridToken or 0) + 1
env.ChliseHubCollectGeneration =
    (env.ChliseHubCollectGeneration or 0) + 1
env.ChliseHubBreakGeneration =
    (env.ChliseHubBreakGeneration or 0) + 1

if env.ChliseHubWindow then
    pcall(function()
        env.ChliseHubWindow:Destroy()
    end)
end

if env.ChliseHubGridUI then
    pcall(function()
        env.ChliseHubGridUI:Destroy()
    end)
end
if env.ChliseHubBreakGridUI then
    pcall(function() env.ChliseHubBreakGridUI:Destroy() end)
end

print("====================================")
print(" CHLISEHUB V68 RECOVERY")
print("====================================")

--==================================================
-- 1. RECOVERY
--==================================================

local getConsts =
    (debug and debug.getconstants)
    or getconstants

 function _CHLHelpers.validWorld(t)
    return type(t) == "table"
        and type(rawget(t, "fg")) == "table"
        and type(rawget(t, "bg")) == "table"
        and type(rawget(t, "w")) == "number"
        and type(rawget(t, "h")) == "number"
        and rawget(t, "spawn") ~= nil
end

 function _CHLHelpers.validInv(t)
    return type(t) == "table"
        and type(rawget(t, "slots")) == "table"

end

_CHLHelpers.playerRecovery={checked=0,errors=0,invalid=0,valid=0}

-- State readers differ between game builds. Only position is mandatory;
-- velocity/facing/grounded are optional metadata and are normalized safely.
function _CHLHelpers.isFiniteStateNumber(value)
    return type(value)=="number" and value==value
        and value~=math.huge and value~=-math.huge and math.abs(value)<1000000
end

function _CHLHelpers.stateSnapshot(fn)
    if type(fn)~="function" then return nil,"state reader is not a function" end
    local packed=table.pack(pcall(fn))
    if not packed[1] then return nil,"call-error: "..tostring(packed[2]):sub(1,220) end
    local raw,second=packed[2],packed[3]
    local function field(source,names)
        if source==nil then return nil end
        for _,name in ipairs(names) do
            local ok,value=pcall(function() return source[name] end)
            if ok and value~=nil then return value end
        end
        return nil
    end
    local function number(source,names)
        local value=field(source,names)
        return _CHLHelpers.isFiniteStateNumber(value) and value or nil
    end

    local position=field(raw,{"position","Position","pos","Pos","location","Location"})
    local velocity=field(raw,{"velocity","Velocity","vel","Vel"})
    local x=number(raw,{"x","X","tileX","TileX","gridX","GridX","worldX","WorldX","px","PX"})
        or number(position,{"x","X","tileX","TileX"})
    local y=number(raw,{"y","Y","tileY","TileY","gridY","GridY","worldY","WorldY","py","PY"})
        or number(position,{"y","Y","tileY","TileY"})
    if not x and _CHLHelpers.isFiniteStateNumber(raw)
        and _CHLHelpers.isFiniteStateNumber(second) then
        x,y=raw,second
    end
    if not x or not y then
        return nil,"position unavailable (x="..type(x)..", y="..type(y)..", result="..type(raw)..")"
    end

    local snapshot={}
    if type(raw)=="table" then
        pcall(function() for key,value in pairs(raw) do snapshot[key]=value end end)
    end
    local facing=number(raw,{"facing","Facing","direction","Direction","dir","Dir","face","Face"})
        or (_CHLHelpers.isFiniteStateNumber(packed[4]) and packed[4] or nil)
    local vx=number(raw,{"vx","VX","velocityX","VelocityX","speedX","SpeedX"})
        or number(velocity,{"x","X"})
        or (_CHLHelpers.isFiniteStateNumber(packed[5]) and packed[5] or nil)
    local vy=number(raw,{"vy","VY","velocityY","VelocityY","speedY","SpeedY"})
        or number(velocity,{"y","Y"})
        or (_CHLHelpers.isFiniteStateNumber(packed[6]) and packed[6] or nil)

    snapshot.x=x
    snapshot.y=y
    snapshot.facing=facing and (facing<0 and -1 or 1) or 1
    snapshot.vx=vx or 0
    snapshot.vy=vy or 0
    if snapshot.active==nil then
        local active=field(raw,{"Active","isActive","IsActive"})
        snapshot.active=active==nil and true or active
    end
    if snapshot.grounded==nil then
        local grounded=field(raw,{"onGround","OnGround","isGrounded","IsGrounded","groundedState"})
        if type(grounded)=="boolean" then snapshot.grounded=grounded end
    end
    return snapshot
end

function _CHLHelpers.validState(fn)
    if type(fn)~="function" then return false end
    local stats=_CHLHelpers.playerRecovery
    stats.checked+=1
    local snapshot,reason=_CHLHelpers.stateSnapshot(fn)
    local valid=snapshot~=nil and snapshot.active~=false
    if valid then
        stats.valid+=1
    else
        if type(reason)=="string" and reason:sub(1,12)=="call-error: " then
            stats.errors+=1
            stats.firstError=stats.firstError or reason:sub(13,240)
        else
            stats.invalid+=1
            stats.firstShape=stats.firstShape or tostring(reason or "state reader returned inactive data"):sub(1,240)
        end
    end
    return valid
end
 function _CHLHelpers.playerRecoverySummary()
    local s=_CHLHelpers.playerRecovery
    if s.checked==0 then return "Player: fungsi state() tidak ditemukan dalam hasil pemindaian." end
    return "Player: diuji "..s.checked..", valid "..s.valid..", error "..s.errors..", format berbeda "..s.invalid
        ..(s.firstError and (" | Error: "..s.firstError) or "")
        ..(s.firstShape and (" | Format: "..s.firstShape) or "")
end

_CHLHelpers.recoveryReport=(function()
return function(missing,stats,en)
    stats=stats or {}
    local function tr(id,english) return en and english or id end
    local labels={World=tr('Peta world','World map'),Inventory=tr('Data tas','Inventory data'),
        Player=tr('Data karakter','Character data'),Place=tr('Fungsi pasang blok','Block placement'),ItemDB=tr('Database item','Item database')}
    local messages={
        World=tr('Peta world belum terbaca','World map unavailable'),
        Inventory=tr('Data tas belum terbaca','Inventory data unavailable'),
        Player=tr('Data karakter belum ditemukan','Character data not found'),
        Place=tr('Fungsi pasang blok belum ditemukan','Block placement unavailable'),
        ItemDB=tr('Database item belum terbaca','Item database unavailable')}
    local names={}
    for _,key in ipairs(missing) do names[#names+1]=labels[key] or key end
    local title=#missing==1 and messages[missing[1]] or
        (#missing..tr(' bagian game belum terbaca',' game components unavailable'))
    local explanation=tr('Hub belum dapat membaca: ','The hub cannot read: ')..table.concat(names,', ')..'.'
    if #missing==1 and missing[1]=='Player' then
        if (stats.errors or 0)>0 and (stats.invalid or 0)==0 then
            local err=(stats.firstError or ''):lower()
            local blocked=err:find('capability',1,true) or err:find('permission',1,true) or err:find('security',1,true)
            title=blocked and tr('Pembacaan data karakter dibatasi','Character data access restricted')
                or tr('Data karakter gagal dibaca','Character data read failed')
            explanation=blocked and tr('Executor menolak akses saat skrip membaca posisi dan gerakan karakter.',
                'The executor denied access while reading character position and movement.')
                or tr('Pembaca posisi dan gerakan karakter ditemukan, tetapi gagal saat dijalankan.',
                    'The character position and movement reader was found but failed when called.')
        elseif (stats.invalid or 0)>0 then
            title=tr('Format data karakter belum cocok','Character data format mismatch')
            explanation=tr('Data posisi atau gerakan yang ditemukan belum sesuai format yang diperlukan hub.',
                'The detected position or movement data does not match the format required by the hub.')
        else
            explanation=tr('Skrip belum menemukan pembaca posisi dan gerakan karakter.',
                'The script has not found the character position and movement reader.')
        end
    end
    explanation=explanation..tr(' Menu otomatis belum dimuat.',' Automation controls have not loaded.')
    local action=tr('Jika masih loading, tunggu sampai karakter bisa berjalan, lalu jalankan ulang hub.\n'
        ..'Jika karakter sudah bisa berjalan dan status ini tetap muncul, buka Detail pemeriksaan. Rincian format posisi akan dicatat agar adapter bisa disesuaikan.',
        'If the game is loading, wait until the character can move, then run the hub again.\n'
        ..'If the character can already move and this persists, open Details. The detected position schema will be recorded for adapter compatibility.')
    local details=tr('Belum terbaca: ','Unavailable: ')..table.concat(names,', ')
    if table.find(missing,'Player') then
        details=details..'\n'..tr('Pembaca karakter diperiksa: ','Character readers checked: ')..tostring(stats.checked or 0)
            ..tr(' | Gagal: ',' | Errors: ')..tostring(stats.errors or 0)
            ..tr(' | Format berbeda: ',' | Format mismatches: ')..tostring(stats.invalid or 0)
        if stats.firstError then details=details..'\nError: '..stats.firstError end
        if stats.firstShape then details=details..'\n'..tr('Format ditemukan: ','Detected format: ')..stats.firstShape end
    end
    return {title=title,explanation=explanation,action=action,details=details}
end
end)()

 function _CHLHelpers.constantsOf(fn)
    if type(getConsts) ~= "function" then
        return {}
    end

    local ok, values = pcall(getConsts, fn)

    if ok and type(values) == "table" then
        return values
    end

    return {}
end

do
 local make=(function()
return function(api)
 local stats={checked=0,metadataErrors=0,constantsErrors=0,signatureMismatch=0,missing={}}
 local function valid(fn)
  if type(fn)~='function'then return false end
  stats.checked+=1
  if api.info then
   local ok,n,vararg=pcall(api.info,fn,'a')
   if ok and type(n)=='number' then
    if (n~=6 and n~=7) or vararg then stats.signatureMismatch+=1;return false end
   else
    stats.metadataErrors+=1
    if not stats.firstMetadata then stats.firstMetadata=tostring(n)end
   end
  end
  local ok,c=pcall(api.constants,fn)
  if not ok or type(c)~='table'then
   stats.constantsErrors+=1
   if not stats.firstConstants then stats.firstConstants=tostring(c)end
   return false
  end
  local flags={tile=false,send=false,layer=false,placedAt=false,flips=false}
  for _,v in pairs(c)do
   if v=='tile'or v=='SetTile'then flags.tile=true
   elseif type(v)=='string'and flags[v]~=nil then flags[v]=true end
  end
  local matches=true
  for key,on in pairs(flags)do
   if not on then stats.missing[key]=(stats.missing[key]or 0)+1;matches=false end
  end
  return matches
 end
 return valid,stats
end

 end)()
 _CHLHelpers.validPlace,_CHLHelpers.placeRecovery=make({
  info=debug and debug.info,
  constants=function(fn)
   assert(type(getConsts)=='function','Executor constants API unavailable')
   return getConsts(fn)
  end})
end

-- V67 FIX: Delta may expose proxy/signal-backed tables through getgc().
-- Numeric indexing on those objects can throw an error (e.g. Signal::2).
-- Never index a candidate without pcall, and do not trust metatables.
 function _CHLHelpers.safeItemName(candidate, itemId)
    local ok, name = pcall(function()
        if type(candidate) ~= "table" then return nil end
        local item = rawget(candidate, itemId)
        if type(item) ~= "table" then return nil end
        return rawget(item, "name")
    end)
    return ok and name or nil
end

 function _CHLHelpers.validDB(candidate)
    return _CHLHelpers.safeItemName(candidate, 2) == "Dirt"
        and _CHLHelpers.safeItemName(candidate, 340) == "Chandelier"
        and _CHLHelpers.safeItemName(candidate, 3004) == "Fish Tank"
end

if type(getgc) ~= "function" then
    warn("[ChliseHub] getgc unavailable")
    return
end


-- Menu navigation stays in the same Roblox session. Wait without GC polling.

-- Shared by startup/menu and the running Universal Auto Return.
do
    local core={menu=nil,world=nil,nextScan=0,menuMatches=0,worldMatches=0}
    env.ChliseHubReturnCore=core
    function core.setHints(worldHint,menuHint)
        if type(worldHint)=="table" and type(rawget(worldHint,"enter"))=="function" then core.world=worldHint end
        if type(menuHint)=="table" and type(rawget(menuHint,"enter"))=="function" then core.menu=menuHint end
    end
    function core.scan()
        if os.clock()<core.nextScan then return end
        core.nextScan=os.clock()+10
        local menus,worlds={},{}
        local function offer(value,source)
            if type(value)~="table" or type(rawget(value,"enter"))~="function" then return end
            if type(rawget(value,"openPicker"))=="function" or source=="menu-module" then
                menus[value]=true
            elseif source=="world-module" or _CHLHelpers.validWorld(value) then
                worlds[value]=true
            end
        end
        if type(getgc)=="function" then
            local ok,objects=pcall(getgc,true)
            if ok and type(objects)=="table" then
                for _,value in pairs(objects) do offer(value,"gc") end
            end
        end
        -- Resolve only already-loaded modules with explicit Menu/World names.
        if type(getloadedmodules)=="function" then
            local ok,modules=pcall(getloadedmodules)
            if ok and type(modules)=="table" then
                for _,module in ipairs(modules) do
                    if typeof(module)=="Instance" and module:IsA("ModuleScript") then
                        local name=module.Name:lower()
                        if name=="menu" or name=="worldmenu" or name=="worldpicker" or name=="world" then
                            local loaded,value=pcall(require,module)
                            if loaded then offer(value,name=="world" and "world-module" or "menu-module") end
                        end
                    end
                end
            end
        end
        local menuCandidate,worldCandidate
        core.menuMatches=0;core.worldMatches=0
        for value in pairs(menus) do core.menuMatches+=1;menuCandidate=value end
        for value in pairs(worlds) do core.worldMatches+=1;worldCandidate=value end
        if core.menuMatches==1 then core.menu=menuCandidate end
        if core.worldMatches==1 then core.world=worldCandidate end
    end
    function core.enter(target,worldHint,menuHint)
        if type(target)~="string" or target=="" then return false,"World tujuan belum tersimpan" end
        core.setHints(worldHint,menuHint)
        if not core.menu and not core.world then
            local refs=env.ChliseHubRefs
            if type(refs)=="table" then core.setHints(refs.world,nil) end
            core.scan()
        end
        -- Preserve the existing Return order: menu.enter, then world.enter.
        if core.menu then
            local ok,result=pcall(core.menu.enter,target)
            if ok and result~=false then return true,"menu.enter" end
            core.menu=nil
        end
        if core.world then
            local ok,result=pcall(core.world.enter,target)
            if ok and result~=false then return true,"world.enter" end
            core.world=nil
        end
        return false,"Native belum siap (menu="..core.menuMatches..", world="..core.worldMatches..")"
    end
    env.ChliseHubEnterPreviousWorld=function(target)
        return core.enter(target)
    end
end

function _CHLHelpers.waitForWorldMenu()
    local owner=env.ChliseHubBootGuard
    local waited=false
    local function visible()
        local menu=playerGui:FindFirstChild("MenuGui")
        if not menu or (menu:IsA("ScreenGui") and not menu.Enabled) then return false end
        local picker=menu:FindFirstChild("WorldPicker")
        return picker~=nil and picker:IsA("GuiObject") and picker.Visible==true
    end
    while visible() do
        if env.ChliseHubBootGuard~=owner or (owner and owner.state=="stopped") then return false end
        if owner then owner.state="waiting";owner.waitAlive=os.clock() end
        if not waited then
            waited=true
            print("[CH WORLD WAIT] Free: pilih world secara manual untuk memuat hub.")
            if statusText and statusText.Parent then statusText.Text="ChliseHub Free • Pilih world untuk melanjutkan..." end
        end
        task.wait(0.5)
    end
    if env.ChliseHubBootGuard~=owner then return false end
    if owner then owner.state="loading";owner.started=os.clock();owner.waitAlive=nil end
    if waited then task.wait(1.5) end
    return true
end


local refs = {}
-- Never trust a cached inventory from an older script instance.
-- Keep it only as an auditable candidate, not as a preferred source.
local previousRefs = env.ChliseHubRefs
local previousInv = type(previousRefs) == "table" and previousRefs.inv or nil
local candidates = {}
local seen = {}
local gcObjects = {}

for attempt = 1, 15 do
    if not _CHLHelpers.waitForWorldMenu() then return end
    local ok, objects = pcall(function()
        return getgc(true)
    end)

    if ok and type(objects) == "table" then
        gcObjects = objects

        for _, obj in pairs(objects) do
            if type(obj) == "table" then

                if not refs.world
                    and _CHLHelpers.validWorld(obj) then
                    refs.world = obj
                end

                if not refs.inv
                    and _CHLHelpers.validInv(obj) then
                    refs.inv = obj
                end

                if not refs.state then
                    local fn = rawget(obj, "state")

                    if _CHLHelpers.validState(fn) then
                        refs.state = fn
                    end
                end

            elseif type(obj) == "function"
                and not seen[obj] then

                seen[obj] = true

                if _CHLHelpers.validPlace(obj) then
                    table.insert(candidates, obj)
                end
            end
        end
    end

    if refs.world and refs.inv
        and refs.state and #candidates > 0 then
        break
    end

    if attempt < 15 then
        task.wait(0.7)
    end
end

if #candidates == 1 then
    refs.place = candidates[1]
end

local db = env.ChliseHubItemDB
local dbSource = "cached"

-- Delta may not implement decompile(). Try safe alternatives first.
 function _CHLHelpers.considerDB(value, sourceName)
    local ok, isValid = pcall(_CHLHelpers.validDB, value)
    if ok and isValid then
        db = value
        dbSource = sourceName
        return true
    end
    return false
end

if not _CHLHelpers.validDB(db) then
    db = nil
    dbSource = "missing"

    -- Search only objects already exposed by the executor.
    for _, object in pairs(gcObjects) do
        if type(object) == "table" and _CHLHelpers.considerDB(object, "getgc table") then
            break
        end
    end
end

if not _CHLHelpers.validDB(db) then
    -- Some executors have getloadedmodules but not decompile.
    -- Restrict require() to item/database-looking module names.
    local moduleCandidates = {}
    local seenModules = {}
    local function offerModule(module)
        if typeof(module) ~= "Instance" or not module:IsA("ModuleScript") then return end
        if seenModules[module] then return end
        local name = module.Name:lower()
        if name:find("item") or name:find("database")
            or name:find("catalog") or name:find("blockdata") then
            seenModules[module] = true
            moduleCandidates[#moduleCandidates + 1] = module
        end
    end

    if type(getloadedmodules) == "function" then
        local ok, modules = pcall(getloadedmodules)
        if ok and type(modules) == "table" then
            for _, module in ipairs(modules) do offerModule(module) end
        end
    end

    local rs = game:GetService("ReplicatedStorage")
    for _, descendant in ipairs(rs:GetDescendants()) do
        offerModule(descendant)
    end

    for _, module in ipairs(moduleCandidates) do
        -- Never execute unknown unrelated modules. require() is guarded.
        local ok, result = pcall(require, module)
        if ok and _CHLHelpers.considerDB(result, "ModuleScript: " .. module:GetFullName()) then
            break
        end
    end
end

if not _CHLHelpers.validDB(db) and type(getloadedmodules) == "function"
    and type(decompile) == "function" then
    local ok, modules = pcall(getloadedmodules)
    if ok and type(modules) == "table" then
        for _, module in ipairs(modules) do
            if typeof(module) == "Instance" and module:IsA("ModuleScript") then
                local success, source = pcall(decompile, module)
                if success and type(source) == "string"
                    and source:find('name = "Dirt"', 1, true)
                    and source:find('name = "Chandelier"', 1, true) then
                    local loaded, result = pcall(require, module)
                    if loaded and _CHLHelpers.considerDB(result, "decompile: " .. module.Name) then
                        break
                    end
                end
            end
        end
    end
end

env.ChliseHubRefs = refs
env.ChliseHubItemDB = db

local ready =
    refs.world ~= nil
    and refs.inv ~= nil
    and refs.state ~= nil
    and refs.place ~= nil
    and _CHLHelpers.validDB(db)

print("[Recovery] World:", refs.world ~= nil)
print("[Recovery] Inventory candidate:", refs.inv ~= nil)
print("[Recovery] Inventory not yet verified against game UI")
print("[Recovery] Player:", refs.state ~= nil)
print("[Recovery] Place:", refs.place ~= nil)
print("[Recovery] ItemDB:", _CHLHelpers.validDB(db), dbSource)

_CHLHelpers.notifyStep("World", refs.world ~= nil)
_CHLHelpers.notifyStep("Inventory kandidat", refs.inv ~= nil, "belum diverifikasi")
_CHLHelpers.notifyStep("Player", refs.state ~= nil)
_CHLHelpers.notifyStep("Place", refs.place ~= nil)
_CHLHelpers.notifyStep("ItemDB", _CHLHelpers.validDB(db), dbSource)

if not ready then
    warn("[ChliseHub V68] Recovery incomplete; opening diagnostic UI")

    -- Show a real UI instead of returning without anything on screen.
    -- Never enable farming controls with an invalid ItemDB.
    local missing = {}
    if not refs.world then missing[#missing+1] = "World" end
    if not refs.inv then missing[#missing+1] = "Inventory" end
    if not refs.state then missing[#missing+1] = "Player" end
    if not refs.place then missing[#missing+1] = "Place" end
    if not _CHLHelpers.validDB(db) then missing[#missing+1] = "ItemDB" end
    local diagnosticEnglish=false
    if type(readfile)=="function" then
        pcall(function()
            local saved=game:GetService("HttpService"):JSONDecode(readfile("ChliseHub/config_"..player.UserId..".json"))
            diagnosticEnglish=type(saved)=="table" and saved.language=="en"
        end)
    end
    local report=_CHLHelpers.recoveryReport(missing,_CHLHelpers.playerRecovery,diagnosticEnglish)
    if not refs.place then
        local p=_CHLHelpers.placeRecovery
        report.details=report.details.."\n"..(diagnosticEnglish and 'Placement candidates: ' or 'Kandidat pasang: ')..#candidates
            ..' | '..(diagnosticEnglish and 'Checked: ' or 'Diperiksa: ')..p.checked
            .."\n"..(diagnosticEnglish and 'Metadata errors: ' or 'Gagal baca parameter: ')..p.metadataErrors
            ..' | '..(diagnosticEnglish and 'Constants errors: ' or 'Gagal baca constants: ')..p.constantsErrors
            ..' | '..(diagnosticEnglish and 'Signature mismatches: ' or 'Parameter berbeda: ')..p.signatureMismatch
        if #candidates>1 then
            report.details=report.details.."\n"..(diagnosticEnglish and 'Several placement functions match; selection was stopped.' or 'Beberapa fungsi pasang cocok; pemilihan dihentikan.')
        elseif p.constantsErrors>0 then
            report.details=report.details.."\n"..(diagnosticEnglish and 'The executor could not read function constants.' or 'Executor gagal membaca constants fungsi.')
        else
            report.details=report.details.."\n"..(diagnosticEnglish and 'No function matches the required placement signature in this game version.' or 'Tidak ada fungsi yang cocok dengan ciri pasang pada versi game ini.')
        end
        if p.firstConstants then report.details=report.details.."\nConstants: "..p.firstConstants end
        if p.firstMetadata then report.details=report.details.."\nMetadata: "..p.firstMetadata end
    end
    report.details=report.details.."\nBuild: "..tostring(env.ChliseHubBootGuard and env.ChliseHubBootGuard.build or "unknown")
    local diagnostic=report.explanation.."\n"..report.details
    env.ChliseHubRecoveryReport=report
    print("[Recovery Detail]",diagnostic)

    local windOK, diagnosticWind = pcall(function()
        local code = game:HttpGet(
            "https://chlisehub.raznar.uk/ui.lua?ui=20261125-section-design-61"
        )
        local f, err = loadstring(code)
        assert(f, err)
        return f()
    end)
    _CHLHelpers.notifyStep("WindUI diagnostic download", windOK and diagnosticWind ~= nil)

    if windOK and diagnosticWind then
        local diagnosticTheme = _CHLHelpers.registerClaudeTheme(diagnosticWind)
            and CHLISE_UI.ThemeName or "Dark"
        local opened, win = pcall(function()
            return diagnosticWind:CreateWindow({
                Title = "ChliseHub | Diagnostics",
                Author = "Chlise Store",
                Icon = "grid-3x3",
                Theme = diagnosticTheme,
                Size = UDim2.fromOffset(350, 300),
            })
        end)
        _CHLHelpers.notifyStep("WindUI diagnostic window", opened and win ~= nil)
        if opened and win then
            env.ChliseHubWindow = win
            _CHLHelpers.applyClaudeTypography(win.Gui)
            _CHLHelpers.applyClaudeTypography(diagnosticWind.ScreenGui)
            _CHLHelpers.applyClaudeTypography(diagnosticWind.DropdownGui)
            _CHLHelpers.applyClaudeTypography(diagnosticWind.NotificationGui)
            win:OnClose(function()
                local guard=env.ChliseHubBootGuard
                if guard then guard.state="stopped";guard.window=nil end
                if notifyGui and notifyGui.Parent then notifyGui:Destroy() end
            end)
            pcall(function()
                win:EditOpenButton({Title="CH", OnlyMobile=false,
                    Enabled=true, Draggable=true})
            end)
            pcall(function()
                local tab = win:Tab({Title="Status", Icon="alert-circle"})
                local section = tab:Section({Title=diagnosticEnglish and "Hub Status" or "Status Hub", Box=true, Opened=true})
                section:Paragraph({Title=report.title, Desc=report.explanation})
                section:Paragraph({Title=diagnosticEnglish and "Next steps" or "Langkah berikutnya", Desc=report.action})
                local detail = tab:Section({Title=diagnosticEnglish and "Details" or "Detail pemeriksaan", Box=true, Opened=false})
                detail:Paragraph({Title=diagnosticEnglish and "Detection results" or "Hasil deteksi", Desc=report.details})
            end)
        end
    end
    _CHLHelpers.notifyStep("PNB", false, diagnostic)
    _CHLHelpers.hideStartupStatus()
    return
end
_CHLHelpers.notifyStep("Recovery lengkap", true)

local world = refs.world
local inv = refs.inv
-- The native world table is created ONCE per session and reused for every
-- world, so tostring(world) never changes. Key saved positions/grids by the
-- live world name instead; an empty name (loading/picker) never matches a
-- named world.
-- Stored on refs (not a new top-level local): the outer chunk is close to
-- Luau's 200-register limit.
function refs.worldKey()
    local ok, name = pcall(rawget, world, "name")
    name = ok and type(name) == "string" and name or ""
    if name == "" then return "world:<none>" end
    return "world:" .. name
end
-- Config is initialized BEFORE Place/Break/Collect/Farm/Drop build their UI.
-- Never persist running toggles; only settings selected by the player.
local config={}
do
    local http=game:GetService("HttpService")
    local folder="ChliseHub"
    local path=folder.."/config_"..player.UserId..".json"
    local name=rawget(world,"name")
    name=type(name)=="string" and name or ""
    local canFile=type(readfile)=="function"
        and type(writefile)=="function" and type(isfile)=="function"
    local loaded
    if canFile then
        local ok,exists=pcall(isfile,path)
        if ok and exists then
            local okRead,raw=pcall(readfile,path)
            if okRead and type(raw)=="string" then
                local okDecode,data=pcall(http.JSONDecode,http,raw)
                if okDecode and type(data)=="table" and data.schema==1 then
                    loaded=data
                end
            end
        end
    end
    config.StartMinimized=not (loaded and loaded.startMinimized==false)
    config.Language=loaded and loaded.language=="en" and "en" or "id"
    config.AutoSave=not (loaded and loaded.autoSave==false)
    config.AutoReturn=false
    config.LastWorld=name~="" and name or (loaded and type(loaded.lastWorld)=="string" and loaded.lastWorld or nil)
    config.AutoExecute=false
    config.Farm=loaded and type(loaded.farm)=="table" and loaded.farm or {}
    config.PNB=loaded and type(loaded.pnb)=="table" and loaded.pnb or {}
    config.Chat=loaded and type(loaded.chat)=="table" and loaded.chat or {}
    config.Rotation=loaded and type(loaded.rotation)=="table" and loaded.rotation or {}
    config.Worlds=loaded and type(loaded.worlds)=="table" and loaded.worlds or {}
    config.Guard=loaded and type(loaded.guard)=="table" and loaded.guard or {}
    config.Path=path
    config.Paused=false
    config.Status=loaded and "Config loaded" or
        (canFile and "No config file yet" or "Executor file API unavailable")
    local worldKey=refs.worldKey()
    local entry=name~="" and config.Worlds[name] or nil
    local function validOffsets(list)
        if type(list)~="table" then return nil end
        local result={}
        for _,o in ipairs(list) do
            if type(o)=="table" and type(o.dx)=="number"
                and type(o.dy)=="number" and o.dx%1==0 and o.dy%1==0
                and math.abs(o.dx)<=2 and math.abs(o.dy)<=2
                and (o.dx~=0 or o.dy~=0) then
                result[#result+1]={dx=o.dx,dy=o.dy}
            end
        end
        return result
    end
    if type(entry)=="table" then
        local place=validOffsets(entry.place)
        if place then env.ChliseHubSavedPlaceGrid={relative=true,offsets=place} end
        local breaks=validOffsets(entry.breakGrid)
        if breaks then env.ChliseHubSavedBreakGrid=breaks end
        local collect=validOffsets(entry.collect)
        if collect then env.ChliseHubSavedCollectPriority=collect end
        if type(entry.drop)=="table" then
            local points={}
            for _,key in ipairs({"seed","block","block2","breakPoint"}) do
                local p=entry.drop.points and entry.drop.points[key]
                if type(p)=="table" then
                    local x,y=p.dropX or p.x,p.dropY or p.y
                    if type(x)=="number" and type(y)=="number"
                        and x>=0 and y>=0 and x<world.w and y<world.h then
                        points[key]={x=p.x,y=p.y,dropX=p.dropX,
                            dropY=p.dropY,facing=p.facing,world=worldKey}
                    end
                end
            end
            env.ChliseHubSavedAutoDrop={world=worldKey,
                points=points,ids=entry.drop.ids or {},
                threshold=entry.drop.threshold or 200,enabled=false}
        end
    end
    placeMs=math.clamp(math.floor(tonumber(config.PNB.placeMs) or 140),140,400)
    config.PNB.placeMs=placeMs
    local lastJson
    config.save=function(force)
        if config.Paused or not canFile then
            config.Status=config.Paused and "Config saving paused" or "Config saving unavailable"
            return false
        end
        -- Save into the world the player is in NOW, not the world that was
        -- loaded when the hub started (the native world table is reused).
        local liveName=rawget(world,"name")
        liveName=type(liveName)=="string" and liveName or ""
        if liveName~="" then
            config.LastWorld=liveName
            env.ChliseHubReturnTarget=liveName
            local snapshot=config.Worlds[liveName] or {}
            local place=env.ChliseHubSavedPlaceGrid
            snapshot.place=type(place)=="table" and place.offsets or {}
            snapshot.breakGrid=env.ChliseHubSavedBreakGrid or {}
            snapshot.collect=env.ChliseHubSavedCollectPriority or {}
            local drop=env.ChliseHubSavedAutoDrop
            if type(drop)=="table" and drop.world==refs.worldKey() then
                local points={}
                for _,key in ipairs({"seed","block","block2","breakPoint"}) do
                    local p=drop.points and drop.points[key]
                    if type(p)=="table" then
                        points[key]={x=p.x,y=p.y,dropX=p.dropX,
                            dropY=p.dropY,facing=p.facing}
                    end
                end
                snapshot.drop={points=points,ids=drop.ids or {},
                    threshold=drop.threshold or 200}
            end
            config.Worlds[liveName]=snapshot
        end
        local data={schema=1,startMinimized=config.StartMinimized,language=config.Language,autoSave=config.AutoSave,autoExecute=config.AutoExecute,autoReturn=config.AutoReturn,lastWorld=config.LastWorld,
            farm=config.Farm,pnb=config.PNB,chat=config.Chat,
            guard=config.Guard,rotation=config.Rotation,worlds=config.Worlds}
        local ok,json=pcall(http.JSONEncode,http,data)
        if not ok or type(json)~="string" then
            config.Status="JSON encode failed";return false
        end
        if not force and lastJson==json then return true end
        local wrote,err=pcall(function()
            if type(makefolder)=="function" then
                if type(isfolder)~="function" or not isfolder(folder) then
                    pcall(makefolder,folder)
                end
            end
            writefile(path,json)
        end)
        if wrote then
            lastJson=json
            config.Status="Saved"
            return true
        end
        config.Status="Save failed: "..tostring(err)
        warn("[CH CONFIG]",config.Status)
        return false
    end
    config.reset=function()
        config.AutoSave=false
        config.AutoExecute=false
        config.AutoReturn=false
        env.ChliseHubAutoReturnEnabled=false
        if env.ChliseHubAutoExecuteRuntime then pcall(env.ChliseHubAutoExecuteRuntime.stop) end
        config.Paused=true
        if canFile and type(delfile)=="function" then
            local ok,exists=pcall(isfile,path)
            if ok and exists then pcall(delfile,path) end
        end
        config.Status="Reset: re-execute for defaults"
    end
    env.ChliseHubConfig=config
    config.save(true)
    print("[CH CONFIG]",config.Status,path,"world",name)
end

-- V51: ANCH-style inventory discovery. The Inventory module may be absent
-- in this GrowBlox build; that alone must not disable an otherwise usable
-- inventory instance. Prefer references owned by native world functions.
local inventoryModule
pcall(function()
    local rs = game:GetService("ReplicatedStorage")
    local shared = rs:FindFirstChild("Shared")
    local module = shared and shared:FindFirstChild("Inventory")
    if module and module:IsA("ModuleScript") then
        local m = require(module)
        if type(m) == "table" then inventoryModule = m end
    end
end)

 function _CHLHelpers.canAddInventory(obj)
    return _CHLHelpers.validInv(obj) and type(obj.add) == "function"
end

 function _CHLHelpers.getUpvaluesSafe(fn)
    local result = {}
    if type(fn) ~= "function" then return result end
    local all = debug and debug.getupvalues
    if type(all) == "function" then
        local ok, uv = pcall(all, fn)
        if ok and type(uv) == "table" then
            for _, v in pairs(uv) do result[#result + 1] = v end
            return result
        end
    end
    local one = (debug and debug.getupvalue) or getupvalue
    if type(one) ~= "function" then return result end
    for i = 1, 48 do
        local ok, v = pcall(one, fn, i)
        if not ok then break end
        if v ~= nil then result[#result + 1] = v end
    end
    return result
end

local inventorySelected, inventorySource
local inventoryLastScan = 0
 function _CHLHelpers.getGameInventory(force)
    if inventorySelected and _CHLHelpers.canAddInventory(inventorySelected) and not force then
        return inventorySelected, inventorySource
    end
    if not force and os.clock() - inventoryLastScan < 2 then
        return nil, "scan cooldown"
    end
    inventoryLastScan = os.clock()
    _CHLHelpers.hitchMark("getGameInventory scan")
    local entries, known = {}, {}
    local function offer(obj, tag, bonus)
        if not _CHLHelpers.canAddInventory(obj) then return end
        local score = bonus or 0
        if type(obj.count) == "function" then score += 10 end
        if type(obj.room) == "function" then score += 10 end
        if typeof(rawget(obj, "changed")) == "Instance" then score += 5 end
        if inventoryModule then
            local ok, match = pcall(function()
                return getmetatable(obj) == inventoryModule
            end)
            if ok and match then score += 120 end
        end
        if not known[obj] or score > known[obj].score then
            local e = {obj=obj, tag=tag, score=score}
            known[obj] = e
        end
    end
    -- This is the world-native reference path also used by ANCH.
    for _, name in ipairs({"backpackNow", "dropTaken"}) do
        for _, v in ipairs(_CHLHelpers.getUpvaluesSafe(rawget(world, name))) do
            if type(v) == "table" then
                offer(v, "world."..name.." upvalue", name == "backpackNow" and 90 or 45)
            elseif type(v) == "function" and name == "dropTaken" then
                for _, nested in ipairs(_CHLHelpers.getUpvaluesSafe(v)) do
                    if type(nested) == "table" then
                        offer(nested, "dropTaken nested upvalue", 50)
                    end
                end
            end
        end
    end
    offer(inv, "recovered getgc inventory", 12)
    offer(previousInv, "previous script inventory", 0)
    -- v1.0.143 FREEZE FIX: skip the full-heap getgc walk when the world's
    -- own references already gave a strong candidate (backpackNow etc.).
    local strong = false
    for _, e in pairs(known) do
        if e.score >= 45 or (type(e.obj.count) == "function" and type(e.obj.room) == "function") then
            strong = true
        end
    end
    if not strong and type(getgc) == "function" then
        local ok, objects = pcall(getgc, true)
        if ok and type(objects) == "table" then
            for _, obj in pairs(objects) do
                if type(obj) == "table" then offer(obj, "getgc", 0) end
            end
        end
    end
    for _, e in pairs(known) do entries[#entries+1] = e end
    table.sort(entries, function(a,b) return a.score > b.score end)
    for i=1,math.min(5,#entries) do
        local e = entries[i]
        print("[INV V51 CANDIDATE]", i, e.tag, "score", e.score,
            "count", type(e.obj.count)=="function", "room", type(e.obj.room)=="function")
    end
    local best = entries[1]
    if best then
        inventorySelected, inventorySource = best.obj, best.tag
        inv, refs.inv = best.obj, best.obj
        return best.obj, best.tag
    end
    inventorySelected, inventorySource = nil, nil
    return nil, "no instance supporting add() and slots"
end

local liveInventory, inventorySource = _CHLHelpers.getGameInventory(true)
print("[Inventory V51] Module available:", inventoryModule ~= nil)
print("[Inventory V51] Live candidate:", liveInventory ~= nil, inventorySource,
    "(selected by native references; not independently server verified)")

local inventoryUiLast=0
 function _CHLHelpers.refreshInventoryGui(target,force)
    if not target then return false end
    -- PNB collector could Fire a full inventory UI rebuild for EVERY UID.
    -- Batch these cosmetic refreshes; inventory state updates still happen.
    local now=os.clock()
    -- v1.0.146: each Fire rebuilds the native inventory UI (heavy on
    -- mobile/Delta); during Plant it fired ~2x/s -> FPS drop. 1.5 s.
    if not force and now-inventoryUiLast<(env.ChliseHubInvUiInterval or 1.5) then return true end
    inventoryUiLast=now
    local signal = rawget(target, "changed")
    if typeof(signal) == "Instance" and signal:IsA("BindableEvent") then
        return pcall(function() signal:Fire() end)
    end
    return false
end

--==================================================
-- 2. HELPERS
--==================================================

local selectedId = nil
local selectedOffsets = {}
-- V66: only offsets are persistent. The Place anchor is the player's
-- CURRENT tile, recalculated when the player crosses a tile boundary.
-- Break remains independently world-locked; Collect remains player-relative.
local gridAnchor = nil
local gridAnchorWorld = nil

local savedPlaceGrid = env.ChliseHubSavedPlaceGrid
 function _CHLHelpers.restorePlacePreset()
    local p = savedPlaceGrid
    if type(p) ~= "table" or type(p.offsets) ~= "table" then
        return false
    end
    table.clear(selectedOffsets)
    for _, o in ipairs(p.offsets) do
        if type(o) == "table" and type(o.dx) == "number"
            and type(o.dy) == "number"
            and math.abs(o.dx) <= 2 and math.abs(o.dy) <= 2
            and (o.dx ~= 0 or o.dy ~= 0) then
            selectedOffsets[tostring(o.dx) .. "," .. tostring(o.dy)] =
                {dx = o.dx, dy = o.dy}
        end
    end
    return true
end

local running = false
local attempts = 0

local toggleControl
local changingToggle = false
local lastPlaceAt = 0

 function _CHLHelpers.getState()
    local snapshot=_CHLHelpers.stateSnapshot(refs.state)
    if snapshot and _CHLHelpers.isFiniteStateNumber(snapshot.x)
        and _CHLHelpers.isFiniteStateNumber(snapshot.y)
        and snapshot.active~=false then
        return snapshot
    end
    return nil
end

-- V46: Inventory source audit. A random `slots` table is not proof
-- of the actual game inventory. Multiple sources may exist in getgc.
 function _CHLHelpers.slotItemCount(slots, id)
    if type(slots) ~= "table" then return nil end
    local total, found, schema = 0, false, nil
    for k, slot in pairs(slots) do
        if type(slot) == "table" then
            local sid = tonumber(slot.id or slot.itemId or slot.itemID)
            local n = tonumber(slot.n or slot.count or slot.amount or slot.qty)
            if sid == id and n then
                total += n
                found, schema = true, schema or "entry"
            end
        elseif (tonumber(k) == id) and type(slot) == "number" then
            total += slot
            found, schema = true, "keyed"
        end
    end
    return found and total or nil, schema
end

 function _CHLHelpers.inventoryCandidates()
        _CHLHelpers.hitchMark("inventoryCandidates")
    local result, seenInv = {}, {}
    local function offer(obj, tag)
        if _CHLHelpers.validInv(obj) and not seenInv[obj] then
            seenInv[obj] = true
            table.insert(result, {obj=obj, tag=tag})
        end
    end
    offer(inv, "recovered")
    offer(previousInv, "previous")
    if type(getgc) == "function" then
        local ok, objects = pcall(getgc, true)
        if ok and type(objects) == "table" then
            for _, obj in pairs(objects) do
                if type(obj) == "table" and _CHLHelpers.validInv(obj) then
                    offer(obj, "live-gc")
                    if #result >= 50 then break end
                end
            end
        end
    end
    return result
end

-- Use counts only as independent, unverified hints until the correct
-- inventory reference has been identified by a manual pickup delta.
 function _CHLHelpers.countItem(id)
    local active = _CHLHelpers.getGameInventory()
    if active then
        if type(active.count) == "function" then
            local ok, n = pcall(function() return active:count(id) end)
            if ok and type(n) == "number" then return n end
        end
        return _CHLHelpers.slotItemCount(active.slots, id) or 0
    end
    -- No authoritative inventory found. Do not fake a count.
    return _CHLHelpers.slotItemCount(inv and inv.slots, id) or 0
end

 function _CHLHelpers.inventoryAudit(id)
    print("=== V46 INVENTORY SOURCES | Item", id, "===")
    local candidates = _CHLHelpers.inventoryCandidates()
    for i, c in ipairs(candidates) do
        local n, schema = _CHLHelpers.slotItemCount(c.obj.slots, id)
        local slotsN = 0
        for _ in pairs(c.obj.slots) do slotsN += 1 end
        print("[INV SOURCE]", i, c.tag,
            "isCurrent", c.obj == inv,
            "slots", slotsN,
            "itemCount", n == nil and "UNKNOWN" or n,
            "schema", schema or "unknown")
    end
    print("[INV NOTE] UNKNOWN means this source has no matching item entry;")
    print("[INV NOTE] value 0 is NOT proof of a server inventory count.")
    print("===========================================")
end


-- Do NOT mutate inventory locally on placement.
-- A tile appearing locally does not prove a server-side placement.

 function _CHLHelpers.tileAt(layer, x, y)
    if x < 0 or y < 0
        or x >= world.w
        or y >= world.h then
        return nil
    end

    local grid = world[layer]
    local row = grid and grid[y]

    return row and row[x] or nil
end

 function _CHLHelpers.getLayer(id)
    local item = db[id]

    return item and item.background
        and "bg" or "fg"
end

 function _CHLHelpers.canBuild(x, y)
    local fn = world.areas
        and world.areas.mayBuild

    if type(fn) ~= "function" then
        return false
    end

    local ok, allowed = pcall(
        fn, world.lock, x, y
    )

    return ok and allowed == true
end

 function _CHLHelpers.inRange(s, x, y)
    local dx = (x + 0.5) - s.x
    local dy = (y + 0.5) - (s.y - 0.475)

    return dx * dx + dy * dy
        <= MAX_RANGE * MAX_RANGE
end

 function _CHLHelpers.selectedCount()
    local count = 0

    for _ in pairs(selectedOffsets) do
        count += 1
    end

    return count
end

 function _CHLHelpers.stopAuto()
    running = false
    env.ChliseHubGridStop = true
end

 function _CHLHelpers.resetToggle()
    if toggleControl and not changingToggle then
        changingToggle = true

        pcall(function()
            toggleControl:Set(false)
        end)

        changingToggle = false
    end
end

 function _CHLHelpers.activeToken(token)
    return running
        and not env.ChliseHubGridStop
        and env.ChliseHubGridToken == token
end

--==================================================
-- 3. PLACEMENT ANIMATION SYSTEM
--==================================================

local Anim = {
    fn = nil,
    idx = nil,
    set = nil,
    particles = nil,
    swings = 0,
    fallbackFX = 0,
    lastFallbackAt = -10,
    lastDiagnostic = -10
}

local getUpvalue =
    (debug and debug.getupvalue)
    or getupvalue

local setUpvalue =
    (debug and debug.setupvalue)
    or setupvalue

local getUpvalues =
    (debug and debug.getupvalues)
    or getupvalues

-- Identify the game's character arm renderer.

 function _CHLHelpers.isArmFn(fn)
    if type(fn) ~= "function" then
        return false
    end

    -- GrowBlox renderer constants are version/case-sensitive.
    -- Scanner verified "Forearm" and "punchReach" on RenderStepped.
    local forearm,punch=false,false
    for _, c in pairs(_CHLHelpers.constantsOf(fn)) do
        if type(c)=="string" then
            local low=string.lower(c)
            if string.find(low,"forearm",1,true) then forearm=true end
            if string.find(low,"punchreach",1,true) then punch=true end
        end
    end
    return forearm and punch
end

 function _CHLHelpers.readUpvalues(fn)
    if type(getUpvalues) ~= "function" then
        return {}
    end

    local ok, values = pcall(getUpvalues, fn)

    return ok and type(values) == "table"
        and values or {}
end

-- Find a plausible action-state upvalue without
-- replacing an unrelated non-nil object.

local armDiagAt=0
local armFindAt=-10
 function _CHLHelpers.bindArm(fn)
    if type(getUpvalue)~="function"
        or type(setUpvalue)~="function" then return false end
    local candidates={}
    local seenTables=0
    -- debug.getupvalue returns (name,value); some executors return
    -- only value. Read both return conventions without guessing.
    for i=1,32 do
        local ok,first,second=pcall(getUpvalue,fn,i)
        if not ok then break end
        local value=second~=nil and second or first
        if type(value)=="table" then
            seenTables+=1
            -- 2026-11 renderer: ONE shared state table; the arm swing is
            -- driven by state.lastPunchAt (os.clock) + lastPunchKey (tile key).
            -- Verified with ArmDiag2 (manual punch: lastPunchAt == os.clock).
            if type(rawget(value,"lastPunchAt"))=="number"
                and rawget(value,"lastPunchKey")~=nil then
                Anim.state=value
                Anim.fn=fn
                print("[Animation] Arm bound to state.lastPunchAt")
                return true
            end
            do
                local tn=rawget(value,"tagName")
                if type(tn)=="table" and typeof(rawget(tn,"frame"))=="Instance" then
                    Anim.state=value
                    Anim.fn=fn
                    print("[Animation] State bound via tagName (native nametag)")
                    return true
                end
            end
            local t=rawget(value,"t")
            local facing=rawget(value,"facing")
            if (type(t)=="number" or t==nil)
                and (type(facing)=="number" or facing==nil)
                and (t~=nil or facing~=nil)
                and (rawget(value,"x")~=nil or rawget(value,"y")~=nil
                    or (t~=nil and facing~=nil)) then
                candidates[#candidates+1]=i
            end
        end
    end
    if #candidates~=1 then
        if os.clock()-armDiagAt>12 then
            armDiagAt=os.clock()
            print("[Animation] Renderer found; action-state candidates",
                #candidates,"tables",seenTables,
                "| no unsafe upvalue replacement")
        end
        return false
    end
    Anim.fn=fn
    Anim.idx=candidates[1]
    Anim.set=setUpvalue
    print("[Animation] Arm bound at upvalue",Anim.idx)
    return true
end

 function _CHLHelpers.findArm()
    if Anim.fn then return true end
    -- Avoid scanning every renderer callback on each placement.
    if os.clock()-armFindAt<5 then return false end
    armFindAt=os.clock()

    -- First inspect render connections.
    if type(getconnections) == "function" then

        local signals = {
            "RenderStepped",
            "Heartbeat",
            "PreRender",
            "Stepped"
        }

        for _, name in ipairs(signals) do
            local okSignal, signal = pcall(function()
                return RunService[name]
            end)

            if okSignal and signal then
                local ok, connections =
                    pcall(getconnections, signal)

                if ok and type(connections) == "table" then
                    for _, connection in ipairs(connections) do

                        local okFn, renderFn = pcall(function()
                            return connection.Function
                        end)

                        if okFn
                            and type(renderFn) == "function" then

                            -- Renderer itself may be the RenderStepped handler.
                            if _CHLHelpers.isArmFn(renderFn) and _CHLHelpers.bindArm(renderFn) then
                                return true
                            end
                            for _,fn in pairs(_CHLHelpers.readUpvalues(renderFn)) do
                                if _CHLHelpers.isArmFn(fn) and _CHLHelpers.bindArm(fn) then
                                    return true
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    -- Fallback: find matching renderer in the cached GC snapshot.
    for _, fn in pairs(gcObjects) do
        if _CHLHelpers.isArmFn(fn) and _CHLHelpers.bindArm(fn) then return true end
    end
    if os.clock()-armDiagAt>12 then
        armDiagAt=os.clock()
        print("[Animation] Arm not bound | renderer/state not verified")
    end
    return false
end

 function _CHLHelpers.findParticles()
    local found = {}

    for _, obj in pairs(gcObjects) do
        if type(obj) == "table" then
            local mt = getmetatable(obj)

            local place =
                rawget(obj, "place")
                or (
                    type(mt) == "table"
                    and rawget(mt, "place")
                )

            if type(place) == "function"
                and type(rawget(obj, "live")) == "table"
                and type(rawget(obj, "free")) == "table" then

                table.insert(found, obj)
            end
        end
    end

    if #found > 0 then
        Anim.particles = found[1]
        print("[Animation] Particle pool found")
        return true
    end

    return false
end

 function _CHLHelpers.swing(x, y)
    local S=Anim.state
    if S then
        local ok=pcall(function()
            local w=tonumber(world.w) or 100
            local now=os.clock()
            local st=_CHLHelpers.getState()
            local facing=(st and x+0.5<st.x) and -1 or 1
            -- ArmDiag3 (manual punch): the game writes S.action =
            -- {t,x,y,facing,kind="punch"} + lastPunchAt/Key + facing.
            -- The renderer draws the arm from S.action.
            S.action={t=now,x=x+0.5,y=y+0.5,facing=facing,kind="punch"}
            S.lastPunchAt=now
            S.lastPunchKey=y*w+x
            S.facing=facing
        end)
        if ok then Anim.swings+=1 return true end
        Anim.state=nil
        return false
    end
    if not (
        Anim.fn and Anim.idx and Anim.set
    ) then
        return false
    end

    local s = _CHLHelpers.getState()

    if not s then
        return false
    end

    local facing =
        (x + 0.5 < s.x) and -1 or 1

    local action = {
        t = os.clock(),
        x = x + 0.5,
        y = y + 0.5,
        facing = facing,
        kind = "build"
    }

    local ok,result=pcall(Anim.set,Anim.fn,Anim.idx,action)
    if ok and result~=false then
        Anim.swings+=1
        return true
    end
    -- Some executors reject debug.setupvalue for protected callbacks.
    -- Do not keep a stale binding that can never animate.
    Anim.fn,Anim.idx,Anim.set=nil,nil,nil
    if os.clock()-armDiagAt>12 then
        armDiagAt=os.clock()
        warn("[Animation] Arm write failed:",tostring(result))
    end
    return false
end

 function _CHLHelpers.puff(x, y)
    local particles = Anim.particles

    if not particles then
        return false
    end

    local ok = pcall(function()
        particles:place(x + 0.5, y + 0.5)
    end)

    return ok
end

 function _CHLHelpers.fallbackActionFX(x,y,kind)
    -- The renderer on this GrowBlox revision exposes no VERIFIED writable
    -- arm-action upvalue. Use the game's own already-recovered particle pool
    -- as a lightweight VISUAL fallback; never replace unknown upvalues.
    local now=os.clock()
    if now-(Anim.lastFallbackAt or 0)>=0.15 then
        Anim.lastFallbackAt=now
        if _CHLHelpers.puff(x,y) then Anim.fallbackFX+=1 end
    end
    if now-(Anim.lastDiagnostic or 0)>=20 then
        Anim.lastDiagnostic=now
        print("[CH ANIMATION]",kind,"| arm bound",Anim.fn~=nil,
            "| native FX fallback",Anim.particles~=nil,
            "| swings",Anim.swings,"fx",Anim.fallbackFX)
    end
end

 function _CHLHelpers.placeAnimation(x, y, id)
    -- Native Place continues to own gameplay; this is client-only visual.
    if not Anim.fn then _CHLHelpers.findArm() end
    local armPlayed=_CHLHelpers.swing(x,y)
    local item=db[id]
    local isSeed=item and item.kind=="seed"
    if not armPlayed then
        -- Seeds previously showed NO animation at all when arm binding
        -- failed. Display native local particle feedback for both types.
        _CHLHelpers.fallbackActionFX(x,y,"Place")
    elseif not isSeed then
        _CHLHelpers.puff(x,y)
    end
end

print("[Animation] Finding arm renderer...")

do -- one-time animation probe; release temporary registers afterwards
    local armReady = _CHLHelpers.findArm()
    local particleReady = _CHLHelpers.findParticles()
    print("[Animation] Arm:", armReady,
        "| native renderer unavailable means local particle fallback")
    print("[Animation] Particles:", particleReady)
end

env.ChliseHubAnimation = Anim

-- V65: Native world drop check, used by Place only. Collect runs on its
-- independent loop. Any positive-amount drop on a tile blocks placement.
-- No local drop removal or inventory spoofing is performed here.
-- Only the LAST explicitly selected Collect priority tile may keep
-- Place/Break cycling when a dropped item remains on that tile.
-- Other priority tiles retain the original drop protection.
 function _CHLHelpers.isFinalCollectPriorityTile(x, y)
    local last = env.ChliseHubCollectLastPriorityOffset
    if type(last) ~= "table" or type(last.dx) ~= "number"
        or type(last.dy) ~= "number" then return false end
    local s = _CHLHelpers.getState()
    if not s then return false end
    return x == math.floor(s.x) + last.dx
        and y == math.floor(s.y - 0.475) + last.dy
end

-- Local presentation quarantine for repeatedly refused pickup UIDs.
do
    local previous=env.ChliseHubHiddenCollectDrops
    if type(previous)=="table" and type(previous.restoreAll)=="function" then
        pcall(previous.restoreAll,previous.worldName==tostring(rawget(world,"name") or ""))
    end
    local hidden={worldName=tostring(rawget(world,"name") or ""),entries={}}
    env.ChliseHubHiddenCollectDrops=hidden
    local function restore(record,show)
        local drop=record.drop
        if drop.chliseHiddenRejected==record then
            drop.chliseHiddenRejected=nil
            drop.display=record.display
            drop.chliseZeroRefusals=0
            drop.failN=0
            if type(_CHLHelpers.collectGhostRestored)=="function" then
                _CHLHelpers.collectGhostRestored(drop)
            end
        end
        if show and typeof(record.frame)=="Instance" then
            pcall(function()
                if record.frame.Parent==nil and record.parent then record.frame.Parent=record.parent end
                record.frame.Visible=not drop.culled and not drop.flown
            end)
        end
    end
    function hidden.restoreAll(show)
        for uid,record in pairs(hidden.entries) do
            restore(record,show)
            hidden.entries[uid]=nil
        end
    end
    local function syncWorld()
        local name=tostring(rawget(world,"name") or "")
        if hidden.worldName~=name then hidden.restoreAll(false);hidden.worldName=name end
    end
    function _CHLHelpers.isHiddenCollectDrop(drop)
        if type(drop)~="table" then return false end
        syncWorld()
        local record=hidden.entries[drop.uid]
        if not record then return false end
        if record.drop~=drop or record.id~=drop.id or record.n~=drop.n
            or record.x~=drop.x or record.y~=drop.y or record.frame~=drop.frame then
            restore(record,record.drop==drop and record.frame==drop.frame)
            hidden.entries[drop.uid]=nil
            return false
        end
        -- Native culling can toggle Visible again; an unparented frame stays hidden.
        if typeof(record.frame)=="Instance" then
            pcall(function() record.frame.Visible=false;record.frame.Parent=nil end)
        end
        return true
    end
    function _CHLHelpers.hideRejectedCollectDrop(drop)
        if type(drop)~="table" or type(drop.uid)~="number"
            or (tonumber(drop.n) or 0)<=0 then return false end
        if _CHLHelpers.isHiddenCollectDrop(drop) then return true end
        if drop.display then return false end
        local record={drop=drop,id=drop.id,n=drop.n,x=drop.x,y=drop.y,
            frame=drop.frame,display=drop.display}
        if typeof(drop.frame)=="Instance" then
            pcall(function() record.parent=drop.frame.Parent end)
        end
        hidden.entries[drop.uid]=record
        drop.chliseHiddenRejected=record
        drop.display=true -- prevent the native client pickup worker retrying this ghost
        _CHLHelpers.isHiddenCollectDrop(drop)
        print("[COLLECT LOCAL HIDDEN] UID",drop.uid,"ID",drop.id,
            "| 3 zero responses; not awarded; restore on fresh drop data")
        return true
    end
    local owner=env.ChliseHubBootGuard
    task.spawn(function()
        while env.ChliseHubBootGuard==owner and owner and owner.state~="stopped" do
            task.wait(0.5)
            syncWorld()
            for _,record in pairs(hidden.entries) do
                _CHLHelpers.isHiddenCollectDrop(record.drop)
            end
        end
    end)
end

local placeDropLogAt = {}
 function _CHLHelpers.markPNBBreak(x,y,layer)
    local state=_CHLHelpers.pnbDropState
    local name=tostring(rawget(world,"name") or "")
    if not state or state.name~=name or state.fg~=world.fg then
        state={name=name,fg=world.fg,tiles={}}
        _CHLHelpers.pnbDropState=state
    end
    state.tiles[x..","..y]={layer=layer,at=os.clock()}
end

 function _CHLHelpers.pnbDropSettling(x,y)
    local state=_CHLHelpers.pnbDropState
    if not state or state.name~=tostring(rawget(world,"name") or "")
        or state.fg~=world.fg then return false end
    local key=x..","..y
    local record=state.tiles[key]
    if not record then return false end
    if os.clock()-record.at>5 then state.tiles[key]=nil;return false end
    if _CHLHelpers.tileAt(record.layer,x,y)~=0 then record.emptyAt=nil;return false end
    record.emptyAt=record.emptyAt or os.clock()
    if os.clock()-record.emptyAt<0.25 then return true end
    state.tiles[key]=nil
    return false
end

 function _CHLHelpers.hasDropAtPlaceTile(x, y, forceFresh)
    if _CHLHelpers.pnbDropSettling(x,y) then return true end
    local listFn=rawget(world,"dropList")
    if type(listFn)~="function" then return nil end
    local now=os.clock()
    local cache=_CHLHelpers.placeDropCache
    local name=tostring(rawget(world,"name") or "")
    if forceFresh or not cache or cache.name~=name or cache.fg~=world.fg
        or now-cache.at>=0.05 then
        local ok,drops=pcall(listFn)
        if not ok or type(drops)~="table" then return nil end
        cache={name=name,fg=world.fg,at=now,tiles={}}
        for _,drop in pairs(drops) do
            if type(drop)=="table" and type(drop.x)=="number" and type(drop.y)=="number"
                and (tonumber(drop.n) or 0)>0 and not _CHLHelpers.isHiddenCollectDrop(drop) then
                -- Native drop sprites are 0.6 tiles wide/high; their visible
                -- bounds can overlap a tile beside the floored center.
                local minX,maxX=math.floor(drop.x-0.3),math.floor(drop.x+0.3-0.000001)
                local minY,maxY=math.floor(drop.y-0.3),math.floor(drop.y+0.3-0.000001)
                for ty=math.max(0,minY),math.min(world.h-1,maxY) do
                    for tx=math.max(0,minX),math.min(world.w-1,maxX) do
                        local key=tx..","..ty
                        local bucket=cache.tiles[key] or {}
                        cache.tiles[key]=bucket
                        bucket[#bucket+1]=drop
                    end
                end
            end
        end
        _CHLHelpers.placeDropCache=cache
    end
    for _,drop in ipairs(cache.tiles[x..","..y] or {}) do
        if (tonumber(drop.n) or 0)>0 and not _CHLHelpers.isHiddenCollectDrop(drop) then
            return true,drop
        end
    end
    return false
end

 function _CHLHelpers.logPlaceDropSkip(x, y, drop)
    local k = tostring(x) .. "," .. tostring(y)
    local now = os.clock()
    if now - (placeDropLogAt[k] or -100) >= 2 then
        placeDropLogAt[k] = now
        print("[PLACE SKIP DROP]", k,
            "UID", drop and drop.uid or "unknown",
            "ID", drop and drop.id or "unknown")
    end
end

--==================================================
-- 4. SIMULATED PLACE
--==================================================

 function _CHLHelpers.placeStock(id)
    local bfg=env.ChliseHubBFGRuntime
    if bfg and bfg.active then return bfg.valid(id) and 1 or 0 end
    return _CHLHelpers.countItem(id)
end
 function _CHLHelpers.placeAllowed(x,y)
    local bfg=env.ChliseHubBFGRuntime
    if bfg and bfg.active then return bfg.valid(bfg.id) end
    return _CHLHelpers.canBuild(x,y)
end

 function _CHLHelpers.simulatePlace(x, y, id, token)
    if dropPause or guardPaused then return false, "Auto Drop pause" end
    local item = db[id]

    if not item then
        return false, "Item invalid"
    end

    local layer = _CHLHelpers.getLayer(id)

    local fg = _CHLHelpers.tileAt("fg", x, y)
    local bg = _CHLHelpers.tileAt("bg", x, y)

    if fg == nil or bg == nil then
        return false, "Outside world"
    end

    local current =
        layer == "bg" and bg or fg

    if current ~= 0 then
        return false, "Tile occupied"
    end

    -- Every PNB tile waits for its drops, including the final priority tile.
    do
        local held = _CHLHelpers.hasDropAtPlaceTile(x, y)
        if held == nil then return false, "Drop list unavailable" end
        if held then return false, "Drop still present" end
    end

    local stockBefore = _CHLHelpers.placeStock(id)

    if stockBefore <= 0 then
        return false, "Item habis"
    end

    local s = _CHLHelpers.getState()

    if not s or not _CHLHelpers.inRange(s, x, y) then
        return false, "Out of range"
    end

    if not _CHLHelpers.placeAllowed(x, y) then
        return false, "Build not allowed"
    end

    local nextAllowedAt =
        lastPlaceAt + placeMs / 1000

    while os.clock() < nextAllowedAt do
        if not _CHLHelpers.activeToken(token) then
            return false, "Stopped"
        end

        task.wait(
            math.min(
                0.05,
                math.max(0.001, nextAllowedAt - os.clock())
            )
        )
    end

    if not _CHLHelpers.activeToken(token) then
        return false, "Stopped"
    end

    if _CHLHelpers.tileAt(layer, x, y) ~= 0 then
        return false, "Tile changed"
    end

    -- Player-relative targets become obsolete after crossing a tile.
    local stateNow = _CHLHelpers.getState()
    if not stateNow or not gridAnchor
        or math.floor(stateNow.x) ~= gridAnchor.x
        or math.floor(stateNow.y - 0.475) ~= gridAnchor.y then
        return false, "Player moved"
    end

    -- Recheck after the speed delay: drops can appear while Break runs.
    do
        local held = _CHLHelpers.hasDropAtPlaceTile(x, y)
        if held == nil then return false, "Drop list unavailable" end
        if held then return false, "Drop still present" end
    end

    if _CHLHelpers.placeStock(id) <= 0 then
        return false, "Item habis"
    end

    local freshState = _CHLHelpers.getState()

    if not freshState
        or not _CHLHelpers.inRange(freshState, x, y)
        or not _CHLHelpers.placeAllowed(x, y) then

        return false, "Pre-place check failed"
    end

    -- The animation is local only.
    _CHLHelpers.placeAnimation(x, y, id)

    lastPlaceAt = os.clock()

    if dropPause or guardPaused then return false, "Auto Drop pause" end
    -- Final fresh read after animation/any yielding helper, immediately before sending.
    local held,drop = _CHLHelpers.hasDropAtPlaceTile(x,y,true)
    if held == nil then return false, "Drop list unavailable" end
    if held then
        _CHLHelpers.logPlaceDropSkip(x,y,drop)
        return false, "Drop still present"
    end
    local bfg=env.ChliseHubBFGRuntime
    if bfg and bfg.active then return bfg.place(x,y,id,token) end
    local ok, result = pcall(
        refs.place,
        layer,
        x,
        y,
        id,
        false,
        false
    )

    if not ok then
        return false, tostring(result)
    end

    -- Verify the tile is visible in the world state.
    -- This alone is not proof of server persistence.

    local deadline =
        os.clock() + VERIFY_TIMEOUT

    while os.clock() < deadline do
        
if _CHLHelpers.tileAt(layer, x, y) == id then

    -- V65: visible immediately; do not impose extra 100ms per tile.
    local stockAfter = _CHLHelpers.placeStock(id)
    -- premium.6: native place updates the tile but does not consume the
    -- bag client-side, so PNB never showed the block count going down
    -- (Dirt Farm slow place already debits this way). Debit once.
    if stockAfter == stockBefore and env.ChliseHubPlaceDebit ~= false then
        local bag = _CHLHelpers.getGameInventory()
        if bag and type(bag.remove) == "function"
            and pcall(function() bag:remove(id, 1) end) then
            _CHLHelpers.refreshInventoryGui(bag)
            stockAfter = _CHLHelpers.placeStock(id)
        end
    end
    print("[PLACE OBSERVED]", item.name,
        "Tile:", x, y,
        "Inventory:", stockBefore, "->", stockAfter,
        "Animation:", Anim.swings)
    return true, "Tile visible (not server-verified)"
end


        if not _CHLHelpers.activeToken(token) then
            return false, "Stopped"
        end

        task.wait(0.05)
    end

    return false, "Placement tidak terkonfirmasi"
end


--==================================================
-- 5. WINDUI - V67 DELTA VISIBILITY FIX
--==================================================
-- Match the standalone WindUI configuration verified on Delta.
-- Do NOT move WindUI into PlayerGui with SetParent(): the
-- standalone window was visible when WindUI chose its own parent.

print("[ChliseHub V68] Loading WindUI (Delta visibility fix)...")

local okWind, WindUI = pcall(function()
    local source = game:HttpGet(
        "https://chlisehub.raznar.uk/ui.lua?ui=20261125-section-design-61"
    )
    local fn, compileErr = loadstring(source)
    assert(fn, compileErr)
    return fn()
end)

if not okWind or not WindUI then
    warn("[ChliseHub V68] WindUI failed:", WindUI)
    _CHLHelpers.notifyStep("WindUI", false, tostring(WindUI))
    return
end

_CHLHelpers.notifyStep("WindUI dimuat", true)

-- Custom WindUI theme: near-black surfaces with warm Claude-like orange accents.
-- If this hosted WindUI build does not expose AddTheme/SetTheme, keep the
-- supported Dark theme while still applying the custom palette to local panels.
local themeRegistered,themeError=_CHLHelpers.registerClaudeTheme(WindUI)
if not themeRegistered then
    CHLISE_UI.ActiveTheme = "Dark"
    warn("[ChliseHub UI] Custom theme fallback to Dark:",themeError)
end

-- Important: no WindUI:SetParent() here.
-- Use the EXACT minimal CreateWindow options that were visible
-- during the standalone Delta test, with a smaller mobile size.
local okWindow, Window = pcall(function()
    return WindUI:CreateWindow({
        Title = "ChliseHub",
        Author = "Chlise Store",
        Icon = "grid-3x3",
        Theme = CHLISE_UI.ActiveTheme,
        Size = UDim2.fromOffset(800, 520)
    })
end)

if not okWindow or not Window then
    warn("[ChliseHub V68] Window failed:", Window)
    _CHLHelpers.notifyStep("Window ChliseHub", false, tostring(Window))
    return
end

if Window.Gui then Window.Gui.Parent=playerGui end
env.ChliseHubWindow = Window
_CHLHelpers.applyClaudeTypography(Window.Gui)
_CHLHelpers.applyClaudeTypography(WindUI.ScreenGui)
_CHLHelpers.applyClaudeTypography(WindUI.DropdownGui)
_CHLHelpers.applyClaudeTypography(WindUI.NotificationGui)
if config.StartMinimized then Window:Close() end

do
    if env.ChliseHubLanguageRuntime then pcall(env.ChliseHubLanguageRuntime.stop) end
    local catalog={
        ["Tampilan"]="Display",
        ["ON: hub langsung minimize saat dibuka. OFF: tampil normal. Ketuk ikon CH untuk membukanya."]="ON: start the hub minimized. OFF: open normally. Tap the CH icon to open it.",
        ["5x5 mengikuti karakter | C = karakter"]="5x5 follows your character | C = character",
        ["Abaikan Loot Area PNB"]="Ignore Loot in PNB Areas",
        ["Abaikan pemain sekarang"]="Ignore Current Players",
        ["Akses"]="Access",
        ["Aksi"]="Action",
        ["Aksi saat terdeteksi"]="Action on Detection",
        ["Aktif"]="Active",
        ["Aktifkan Penjaga"]="Enable Guard",
        ["Aktifkan toggle untuk membersihkan FG/BG. Jalur memakai pijakan yang tersedia; Dirt tambahan hanya untuk akses yang diperlukan."]="Enable to clear foreground/background. Use existing footholds; add Dirt only where access requires it.",
        ["Aktifkan toggle untuk membersihkan FG/BG. Memakai pijakan yang tersedia dan Dirt tambahan hanya untuk akses yang diperlukan."]="Enable to clear foreground/background. Use existing footholds and add Dirt only where access requires it.",
        ["Ambil item di posisi stok > LOWKEYMOUNTAIN > NPC lwkey > burn > ulang. Hanya item pilihan yang dibakar. Item burn hilang permanen."]="Collect stock items > LOWKEYMOUNTAIN > lwkey NPC > burn > repeat. Burn only the selected item. Burned items are permanently lost.",
        ["Anti AFK Game (lompat saat diam)"]="Game Anti AFK (jump when idle)",
        ["Area PNB per World"]="PNB Areas per World",
        ["Atur Priority Grid 5x5"]="Set Priority Grid 5x5",
        ["Auto Beli"]="Auto Buy",
        ["Auto Beli (Gems)"]="Auto Buy (Gems)",
        ["Auto masuk world setelah hitung mundur 20 detik. Kunjungan manual tetap menjeda aktivitas; perjalanan rotasi memakai alurnya sendiri."]="Rejoin the world after a 20-second countdown. Manual visits still pause activities; world rotation follows its own flow.",
        ["Baca ulang inventory terbaru; pilihan item tetap tersimpan"]="Reload the latest inventory; keep the selected item",
        ["Bahasa"]="Language",
        ["Bahasa Indonesia"]="Indonesian",
        ["Bahasa aktif"]="Active language",
        ["Bahasa antarmuka ChliseHub. Perubahan langsung berlaku dan disimpan."]="ChliseHub interface language. Changes apply immediately and are saved.",
        ["Bahasa diterapkan; gagal menyimpan. Coba Save Config Now."]="Language applied; saving failed. Try Save Config Now.",
        ["Bahasa tersimpan."]="Language saved.",
        ["Bangun lantai di atas kepala per baris. Bahan kurang diproduksi dari seed. OFF menyimpan progres."]="Build floors overhead, row by row. Produce missing materials from seeds. OFF saves progress.",
        ["Batal"]="Cancel",
        ["Batalkan Auto Resume"]="Cancel Auto Resume",
        ["Batas Auto Execute"]="Auto Execute Limits",
        ["Batas Lantai Atas (Y)"]="Top Floor Limit (Y)",
        ["Beli item/paket toko pakai gems otomatis. Harga di bawah dalam gems. Server yang hitung; kalau gems kurang, otomatis berhenti."]="Automatically buy shop items or packs with gems. Prices below are in gems. The server checks the balance; stop automatically when gems run out.",
        ["Belum dipilih"]="Not selected",
        ["Belum disimpan"]="Not saved",
        ["Belum disimpan. Hadap ke tile pasien, lalu simpan."]="Not saved. Face the patient tile, then save.",
        ["Belum siap"]="Not ready",
        ["Berakhir"]="Expires",
        ["Berdiri dekat tile pasien, hadap ke tile itu, lalu simpan. Robot pengganti dipasang dari inventory. Gunakan Auto Surg tanpa menekan alat operasi manual."]="Stand near the patient tile, face it, then save. Replacement robots come from inventory. Do not use surgery tools manually while Auto Surg runs.",
        ["Berdiri di tumpukan item pada world penyimpanan"]="Stand on the item pile in the storage world",
        ["Bergantian"]="Alternate",
        ["Block >= 200 memicu PNB. Setelah PNB: Plant dulu (seed di tas + tanah kosong), lalu Harvest. Seed dipakai Plant selama ada tanah kosong. Jika tempat tanam <= 20: setelah Plant selesai, sisa seed (>= 50) di-drop ke Posisi Drop Seed; refill dari tumpukan nonaktif. Tile tumpukan tidak diambil Collect PNB."]="Block stock of 200 triggers PNB. After PNB: Plant first using carried seeds and empty soil, then Harvest. Keep planting while soil remains. With 20 or fewer planting spots, drop remaining seeds (50 or more) at Seed Drop Position after Plant; pile refill is disabled. PNB Collect excludes the seed pile.",
        ["Block >= 200 memicu PNB. Setelah PNB: Plant dulu (seed di tas + tanah kosong), lalu Harvest. Seed dipakai Plant selama ada tanah kosong. Seed penuh 200 di-drop ke Posisi Drop Seed; seed yang masih bisa ditanam dipakai dahulu. Tile tumpukan tidak diambil Collect PNB."]="Block stock of 200 triggers PNB. After PNB: Plant with carried seeds and empty soil, then Harvest. Use seeds while soil remains. Drop full seed stock of 200 at Seed Drop Position; use plantable seeds first. PNB Collect excludes the seed pile.",
        ["Buka UI Event"]="Open Event UI",
        ["Buka dialog Burn NPC dahulu bila sambungan belum ditemukan"]="Open the Burn NPC dialog first if no connection has been found",
        ["Buka dialog NPC langsung saat berada di world lowkeymountain"]="Open the NPC dialog directly while in lowkeymountain",
        ["Cara Kerja Priority"]="How Priority Works",
        ["Cara Pakai"]="Instructions",
        ["Cara pakai"]="Instructions",
        ["Catatan"]="Notes",
        ["Cek Sambungan Event"]="Check Event Connection",
        ["Cek Stok"]="Check Supplies",
        ["Cek Ulang Semua World"]="Recheck All Worlds",
        ["ChliseHub Free • Pilih world untuk melanjutkan..."]="ChliseHub Free • Choose a world to continue...",
        ["ChliseHub • Memuat data world..."]="ChliseHub • Loading world data...",
        ["Contoh: 10, 53"]="Example: 10, 53",
        ["Daftar World"]="World List",
        ["Dalam world"]="In world",
        ["Delay Setelah Hancur (ms)"]="Delay After Breaking (ms)",
        ["Deteksi pemain per 0,5 detik"]="Check for players every 0.5 seconds",
        ["Drop Seed, Drop Block dan Posisi Break memakai config world masing-masing. World diproses sesuai pekerjaan yang tersedia: tanam, panen, koleksi, atau PNB. World tanpa pekerjaan siap dilewati. Bentuk world bebas. Seed sumber dicek dari dropList saat tiba. OFF menghentikan Farm/PNB/perjalanan."]="Seed Drop, Block Drop and Break Position use each world's own config. Process available Plant, Harvest, Collect or PNB work. Skip worlds with no ready work. Any world shape is supported. Check source seeds in dropList on arrival. OFF stops Farm, PNB and travel.",
        ["Drop item terpilih saat mencapai batas ini (maksimal 200)"]="Drop selected items at this threshold (maximum 200)",
        ["Dukungan Executor"]="Executor Support",
        ["FG dulu, kemudian BG bila FG sudah kosong"]="Clear foreground first, then background once foreground is empty",
        ["Filter Drop"]="Drop Filter",
        ["Fitur PNB belum diaktifkan sampai ItemDB dan referensi valid."]="PNB stays disabled until ItemDB and game references are valid.",
        ["Gems pack (100/1000/dst) tidak ada di sini karena itu dibeli pakai Robux, bukan gems. Pembelian lewat jalur resmi game, jadi efeknya sama seperti klik tombol beli."]="Gem packs (100/1000/etc.) are excluded because they cost Robux. Purchases use the official game flow, like pressing Buy.",
        ["Grid 5x5 relatif karakter, otomatis ikut saat pindah tile"]="5x5 grid follows your character when changing tiles",
        ["Gunakan Grid Place Tersimpan"]="Use Saved Place Grid",
        ["Hapus Area Terakhir World Ini"]="Remove Last Area in This World",
        ["Interval Pukul Dirt (ms)"]="Dirt Punch Interval (ms)",
        ["Item Auto Farm (Seed / Block)"]="Auto Farm Item (Seed / Block)",
        ["Item untuk Place | refresh setelah mendapat item baru"]="Item to place | refresh after receiving new items",
        ["Jeda Tindakan (ms)"]="Action Interval (ms)",
        ["Jeda antar beli (ms)"]="Purchase Interval (ms)",
        ["Jeda antar pukulan. Nilai kecil lebih cepat. Berlaku langsung saat Dirt Farm berjalan."]="Interval between punches. Smaller is faster. Applies immediately while Dirt Farm runs.",
        ["Jeda memastikan tile tetap kosong. Lebih kecil lebih cepat; naikkan jika block muncul kembali. Berlaku saat berjalan."]="Wait to confirm the tile stays empty. Smaller is faster; increase if blocks reappear. Applies while moving.",
        ["Jeda minimum antar placement; skip tile yang masih ada drop (default 140ms)"]="Minimum placement interval; skip tiles with drops (default 140ms)",
        ["Jeda pemeriksaan 250-500ms | minimum Free 250ms; priority terakhir tidak diubah"]="Check interval: 250-500ms | Free minimum 250ms; keep the last priority unchanged",
        ["Jeda sementara atau keluar world"]="Pause activities or leave the world",
        ["Respawn Sekali"]="Respawn Once",
        ["Jeda, keluar world, atau respawn satu kali per pemain yang masuk"]="Pause, leave, or respawn once per arriving player",
        ["Jeda tiap pukulan (default dan minimum 140ms)"]="Interval between punches (default and minimum 140ms)",
        ["Jenis Pasien"]="Patient Type",
        ["Jenis drop di sekitar karakter"]="Types of drops around your character",
        ["Jumlah (0 = sampai gems habis / batas)"]="Quantity (0 = until gems run out / limit)",
        ["Jumlah Pemicu Auto Drop"]="Auto Drop Threshold",
        ["Jumlah per Burn"]="Quantity per Burn",
        ["Kapan mulai Break"]="When to Start Breaking",
        ["Karakter belum siap"]="Character not ready",
        ["Keamanan"]="Safety",
        ["Kecepatan Auto Collect"]="Auto Collect Interval",
        ["Keluar world"]="Leave world",
        ["Kirim status yang MISSING. Ulangi eksekusi setelah perbaikan."]="Report any MISSING status. Run the script again after fixing it.",
        ["Klik offset 5x5 relatif karakter, lalu Selesai; mengikuti saat bergerak"]="Select offsets in a 5x5 grid around your character, then Done; the grid follows movement",
        ["Koneksi & Aktivitas"]="Connection & Activities",
        ["Konfirmasi Break (ms)"]="Break Confirmation (ms)",
        ["Kontrol"]="Controls",
        ["Koordinat Pusat Area"]="Area Center Coordinates",
        ["Lainnya"]="Other",
        ["Langkah berikut"]="Next steps",
        ["Lanjutkan aktivitas yang masih ON setelah aman"]="Resume activities that remain ON once it is safe",
        ["Lompat kecil kalau karakter diam > 45s (fase PNB) -> hindari kick AFK server game"]="Small jump after 45 seconds idle during PNB to avoid the game server AFK kick",
        ["Manual Plant -> Harvest -> Collect | Rotation ada di tab terpisah"]="Manual Plant -> Harvest -> Collect | Rotation has its own tab",
        ["Masuk world lagi (detik)"]="Rejoin World (seconds)",
        ["Matikan Farm, Rotasi, PNB atau movement lain dahulu"]="Stop Farm, Rotation, PNB and other movement first",
        ["Memuat hub; aktivitas yang sebelumnya ON dipulihkan jika Auto Return ON dan world siap. Key premium dibawa untuk teleport sesi ini, tidak disimpan ke config."]="Load the hub and restore activities that were ON if Auto Return is enabled and the world is ready. The premium key is carried for this teleport session and is not saved in config.",
        ["Memuat ulang hub saat teleport/rejoin; terpisah dari Auto Return."]="Reload the hub after teleport or rejoin; independent of Auto Return.",
        ["Memulai operasi"]="Starting surgery",
        ["Menu world"]="World menu",
        ["Minimum Stok Alat (Surg-E)"]="Minimum Tool Stock (Surg-E)",
        ["Mode Break"]="Break Mode",
        ["Movement dan Auto Farm ikut berhenti. Untuk Auto Farm manual, aktifkan lagi dari tab Auto Farm."]="Movement and Auto Farm also stop. For manual Auto Farm, enable it again in the Auto Farm tab.",
        ["Muat ulang item dari inventory"]="Reload items from inventory",
        ["Multi-select | hanya item yang dipilih boleh dibuang"]="Multi-select | only selected items may be dropped",
        ["Native punch | grid 5x5 ikut karakter | tanpa reset"]="Native punch | 5x5 grid follows your character | no reset",
        ["OFF membatalkan semua sesi Farm, perjalanan, Break dan Collect yang dimulai oleh Rotation."]="OFF cancels all Farm, travel, Break and Collect sessions started by Rotation.",
        ["OFF | Grid belum dipilih"]="OFF | No grid selected",
        ["OFF | pilih item dan simpan posisi stok"]="OFF | select an item and save a stock position",
        ["OFF | pilih item di Auto Rotation Premium, lalu isi daftar world"]="OFF | choose items in Auto Rotation Premium, then enter a world list",
        ["ON = mulai beli item terpilih | OFF = berhenti (mati sendiri kalau jumlah tercapai / gems habis)"]="ON starts buying the selected item | OFF stops (automatically stops at the quantity limit or when gems run out)",
        ["ON/OFF manual disimpan; lanjut setelah world siap; PNB memakai Posisi Break"]="Save manual ON/OFF states; resume once the world is ready; PNB uses Break Position",
        ["ON: place & break jalan bareng tanpa gantian. Butuh Auto Collect nyala. Guard drop tetap aktif."]="Place and Break run together. Auto Collect must be ON. Drop protection stays active.",
        ["Operasi berhasil"]="Surgery successful",
        ["Operasi/permintaan masih berjalan"]="Surgery or request is still running",
        ["PNB Simultan (Place + Break barengan)"]="Simultaneous PNB (Place + Break)",
        ["Paket"]="Plan",
        ["Pasang/replant pada grid terpilih"]="Place or replant on selected grid tiles",
        ["Pause Farm + PNB, drop item terpilih, kembali ke posisi Farm terakhir & resume"]="Pause Farm and PNB, drop selected items, then return to the last Farm position and resume",
        ["Pemain yang sudah ada saat ON diabaikan; staff tidak"]="Ignore ordinary players already present when enabled; staff are always detected",
        ["Pemulihan Aktivitas"]="Activity Recovery",
        ["Pengaturan belum tersimpan"]="Settings not saved",
        ["Pengaturan terpisah di AFK & Return. Mematikan Auto Return tidak mematikan antrean loader."]="Separate settings in AFK & Return. Disabling Auto Return does not disable the loader queue.",
        ["Penggunaan"]="Usage",
        ["Penjaga"]="Guard",
        ["Perangkat"]="Device",
        ["Perjalanan Event / Rotasi"]="Event / Rotation travel",
        ["Pilih Bahasa"]="Select Language",
        ["Pilih Dirt atau Platform. Block kosong akan diproduksi dari seed pasangan material."]="Choose Dirt or a Platform. Produce missing blocks from the matching material seeds.",
        ["Pilih Grid Break"]="Select Break Grid",
        ["Pilih Grid Place"]="Select Place Grid",
        ["Pilih Item"]="Select Item",
        ["Pilih Item Auto Drop"]="Select Auto Drop Items",
        ["Pilih Seed dan Block khusus Rotation. Simpan Posisi Break serta Grid Place/Break. Pilihan Auto Farm tidak digunakan oleh Rotation."]="Choose a Seed and Block for Rotation. Save Break Position and Place/Break grids. Rotation does not use the Auto Farm selection.",
        ["Pilih bahan di 'Farm Material' (Dirt), berdiri di baris paling atas area, lalu nyalakan Auto Dirt Farm. Selebar world: baris celah digali bersih (block + background), lantai diisi Dirt, selang-seling turun sampai bedrock. Lubang tangga bergantian di ujung lantai."]="Choose Dirt in Farm Material, stand on the top row, then enable Auto Dirt Farm. Clear alternating gap rows (foreground and background) and fill floor rows with Dirt across the world down to bedrock. Stair openings alternate at floor ends.",
        ["Pilih item, atur jumlah, lalu tekan Beli."]="Choose an item, set the quantity, then enable Auto Buy.",
        ["Posisi"]="Position",
        ["Posisi & Auto Drop"]="Position & Auto Drop",
        ["Posisi Karakter Saat Ini"]="Current Character Position",
        ["Posisi Stok"]="Stock Position",
        ["Posisi Tersimpan"]="Saved Positions",
        ["Profil"]="Profile",
        ["Punch pakai identity 2. ON jika muncul 'Cannot require'"]="Punch with identity 2. Enable if 'Cannot require' appears",
        ["Radius Auto Collect"]="Auto Collect Radius",
        ["Refresh Daftar Item"]="Refresh Item List",
        ["Refresh Item Tas"]="Refresh Inventory Items",
        ["Refresh List Inventory"]="Refresh Inventory List",
        ["Rencana mencakup area atas. Diselaraskan ke pola lantai yang ada (dibulatkan ke atas). Ubah sebelum START."]="Include the upper area. Align upward to the existing floor pattern. Change before START.",
        ["Rotasi Antar World"]="World Rotation",
        ["SELESAI"]="DONE",
        ["Saat OFF"]="When OFF",
        ["Salin Link Discord"]="Copy Discord Link",
        ["Salin offset Place; Break juga mengikuti posisi karakter"]="Copy Place offsets; Break also follows your character",
        ["Selesai"]="Done",
        ["Selesaikan per tile"]="Finish each tile",
        ["Semua pemain"]="All players",
        ["Shop Toko"]="Shop",
        ["Siap"]="Ready",
        ["Siap | posisi config tetap; aktivitas ON menentukan titik kembali"]="Ready | saved positions stay unchanged; active activities determine the return point",
        ["Siapkan robot pasien"]="Prepare a patient robot",
        ["Simpan"]="Save",
        ["Simpan Posisi Break"]="Save Break Position",
        ["Simpan Posisi Drop Block"]="Save Block Drop Position",
        ["Simpan Posisi Drop Block 2"]="Save Block Drop Position 2",
        ["Hapus Posisi Drop Block 2"]="Clear Block Drop Position 2",
        ["Titik pertama untuk menjatuhkan block"]="Primary block drop point",
        ["Cadangan saat titik pertama tidak menerima drop"]="Backup when the primary point cannot accept drops",
        ["Drop Block 1 belum menerima seluruh muatan; pindah ke Drop Block 2"]="Block Drop 1 could not accept the full load; moving to Block Drop 2",
        ["Simpan Posisi Drop Seed"]="Save Seed Drop Position",
        ["Simpan Posisi Stok"]="Save Stock Position",
        ["Simpan Tile Pasien di Depan"]="Save Patient Tile in Front",
        ["Simpan tile lokasi ITEM jatuh"]="Save the tile where the ITEM lands",
        ["Simpan tile pasien dahulu"]="Save a patient tile first",
        ["Sisa waktu"]="Time remaining",
        ["Sisakan Gems (jangan beli kalau sisa < ini)"]="Keep Gems (stop below this balance)",
        ["Status Auto Break"]="Auto Break Status",
        ["Status Auto Drop"]="Auto Drop Status",
        ["Status Auto Farm"]="Auto Farm Status",
        ["Status Auto Place"]="Auto Place Status",
        ["Status Auto Surg"]="Auto Surg Status",
        ["Status Event"]="Event Status",
        ["Status Penjaga"]="Guard Status",
        ["Status Return"]="Return Status",
        ["Status Rotasi World"]="World Rotation Status",
        ["Status aktivitas ON/OFF tersimpan. Auto Return ON memulihkan aktivitas di world aktivitas tersimpan; grid/drop tetap mengikuti world."]="Activity ON/OFF states are saved. Auto Return restores activities in their saved world; grids and drop points remain world-specific.",
        ["Stok Surgery"]="Surgery Supplies",
        ["Stop Auto Surg sebelum mengganti tile"]="Stop Auto Surg before changing the tile",
        ["Tambah Area dari Koordinat"]="Add Area from Coordinates",
        ["Tambah Area dari Posisi Sekarang"]="Add Area at Current Position",
        ["Tambahkan World Sekarang"]="Add Current World",
        ["Tampilkan Area World Sekarang"]="Show Current World Areas",
        ["Tampilkan Panel Auto Return"]="Show Auto Return Panel",
        ["Tampilkan UI Surgery"]="Show Surgery UI",
        ["Tandai area break dan tempat jatuh loot PNB akun lain. Radius 2 mencakup 5x5 tile. Hanya collect keliling yang mengabaikan area ini; collector PNB dan refill seed tetap berjalan. Simpan area di masing-masing akun."]="Mark other accounts' break areas and PNB loot piles. Radius 2 covers 5x5 tiles. Only roaming Collect ignores these areas; PNB Collect and seed refill still run. Save areas separately on each account.",
        ["Tanpa key"]="No key required",
        ["Tap tile berurutan. Tile terakhir = STOCK. Tap lagi untuk hapus. P = pemain."]="Tap tiles in order. The last tile is STOCK. Tap again to remove. P = player.",
        ["Tap tile sesuai urutan 1,2,3... Tile berikutnya hanya setelah tile saat ini kosong."]="Tap tiles in order: 1, 2, 3... Move to the next tile only after the current one is empty.",
        ["Tekan Cek Stok"]="Press Check Supplies",
        ["Tetap berhenti sampai Penjaga dimatikan"]="Stay stopped until Guard is disabled",
        ["Tidak ada"]="None",
        ["Tile Pasien"]="Patient Tile",
        ["Tile di luar world"]="Tile outside world",
        ["Tile pasien disimpan"]="Patient tile saved",
        ["Tile terakhir bertanda STOCK: collect saat stock material <= 50. Tile lain mengikuti urutan. Place menunggu drop habis."]="The last tile is STOCK: collect when material stock is 50 or less. Follow the order for other tiles. Place waits until drops are cleared.",
        ["Titik Per World"]="Positions per World",
        ["Titik kembali setelah drop"]="Return position after dropping",
        ["Tombol luar yang bisa digeser. Menyembunyikan panel tidak mematikan Auto Return."]="Draggable external button. Hiding the panel does not disable Auto Return.",
        ["Train-E gagal; mencoba pasien berikutnya"]="Train-E failed; trying the next patient",
        ["Tunggu aman (detik)"]="Wait Until Safe (seconds)",
        ["Tutup"]="Close",
        ["Urutan kunjungan. Seed/Block memakai pilihan Auto Rotation Premium."]="Visit order. Seed/Block use the Auto Rotation Premium selection.",
        ["Waktu"]="Timing",
        ["Whitelist pemain biasa saja (bukan staff)"]="Whitelist ordinary players only, never staff",
        ["Yang dideteksi"]="Detect",
        ["jenis pasien diubah"]="patient type changed",
        ["menghubungkan Surgery"]="connecting to Surgery",
    }
    local createLocale=function(root,language,catalog)
    local controller={language=language=="en" and "en" or "id"}
    local records=setmetatable({},{__mode="k"})
    local roots={}
    local stopped=false
    local prefixes={
        ["Sukses "]="Success ",["Gagal "]="Failed ",["Langkah "]="Step ",
        ["Memasang "]="Placing ",["Resume belum siap; "]="Resume not ready; ",
    }
    local function phrase(body)
        if catalog[body] then return catalog[body] end
        local check,choice=body:match("^(✓%s+)(.*)$")
        if check then return check..(catalog[choice] or choice) end
        for prefix,translated in pairs(prefixes) do
            if body:sub(1,#prefix)==prefix then return translated..body:sub(#prefix+1) end
        end
        return body
    end
    local function translate(text)
        if controller.language~="en" then return text end
        if catalog[text] then return catalog[text] end
        -- Status segments have fixed captions; item/world names and input stay raw.
        local segments={}
        for part in (text.."|"):gmatch("(.-)|") do
            local before,body,after=part:match("^(%s*)(.-)(%s*)$")
            segments[#segments+1]=before..phrase(body)..after
        end
        return table.concat(segments,"|")
    end
    local function render(instance,record)
        local output=translate(record.source)
        record.rendered=output
        if instance[record.property]~=output then instance[record.property]=output end
    end
    local function bind(instance)
        local property
        if instance:IsA("TextLabel") or instance:IsA("TextButton") then property="Text"
        elseif instance:IsA("TextBox") then property="PlaceholderText" end
        if not property then return end
        local record=records[instance]
        if record and record.connection then return end
        if not record then record={property=property,source=instance[property]};records[instance]=record
        elseif instance[property]~=record.rendered then record.source=instance[property] end
        record.connection=instance:GetPropertyChangedSignal(property):Connect(function()
            local current=instance[property]
            if current==record.rendered then return end
            record.source=current
            render(instance,record)
        end)
        render(instance,record)
    end
    function controller:Bind(container)
        if stopped or roots[container] then return end
        local connections={};roots[container]=connections
        connections[1]=container.DescendantAdded:Connect(bind)
        connections[2]=container.DescendantRemoving:Connect(function(instance)
            local record=records[instance]
            if record and record.connection then record.connection:Disconnect();record.connection=nil end
        end)
        bind(container)
        for _,instance in ipairs(container:GetDescendants()) do bind(instance) end
        connections[3]=container.Destroying:Connect(function()
            roots[container]=nil
            for _,connection in ipairs(connections) do connection:Disconnect() end
            if container==root then controller.stop() end
        end)
    end
    function controller:SetLanguage(value)
        if stopped then return end
        self.language=value=="en" and "en" or "id"
        for instance,record in pairs(records) do
            if record.connection then render(instance,record) end
        end
    end
    function controller.stop()
        if stopped then return end
        stopped=true
        for _,connections in pairs(roots) do
            for _,connection in ipairs(connections) do connection:Disconnect() end
        end
        for instance,record in pairs(records) do
            if record.connection then record.connection:Disconnect();record.connection=nil end
            pcall(function() instance[record.property]=record.source end)
        end
        table.clear(roots);table.clear(records)
    end
    controller:Bind(root)
    return controller
end
    _CHLHelpers.locale=createLocale(Window.Gui,config.Language,catalog)
    env.ChliseHubLanguageRuntime=_CHLHelpers.locale
    local returnGui=playerGui:FindFirstChild("ChliseHubReturnControl")
    if returnGui then _CHLHelpers.locale:Bind(returnGui) end
    local styleGridPopup=WindUI.StyleGridPopup
    function WindUI:StyleGridPopup(frame)
        styleGridPopup(self,frame)
        frame.BackgroundColor3 = CHLISE_UI.Panel
        for _, item in ipairs(frame:GetDescendants()) do
            if item:IsA("TextLabel") or item:IsA("TextButton") or item:IsA("TextBox") then
                item.TextColor3 = CHLISE_UI.Text
                item.Font = Enum.Font.GothamBold
            end
            if item:IsA("TextButton") then
                local caption = string.upper(tostring(item.Text or ""))
                if caption == "RESET" or caption == "BERSIHKAN" or caption == "SELESAI" then
                    item.BackgroundColor3 = CHLISE_UI.OrangeDeep
                else
                    item.BackgroundColor3 = CHLISE_UI.GridIdle
                end
            elseif item:IsA("UIStroke") then
                item.Color = CHLISE_UI.Orange
                item.Transparency = 0.22
                item.Thickness = 1.2
            end
        end
        _CHLHelpers.locale:Bind(frame)
    end
end
do
    local profileOK, profileError = pcall(function()
        local tab = Window:Tab({Title="Profil", Icon="user-round"})
        if tab.Row then tab.Row.LayoutOrder = 0 end
        local page = tab.Page
        if not page then error("Profile page unavailable") end
        local function make(kind, properties, parent)
            local item = Instance.new(kind)
            for name, value in pairs(properties) do item[name] = value end
            item.Parent = parent
            return item
        end
        local white = CHLISE_UI.Text
        local muted = CHLISE_UI.Text
        local red = CHLISE_UI.Orange
        local function label(parent, value, size, bold)
            return make("TextLabel", {BackgroundTransparency=1, Text=value, TextColor3=white,
                TextSize=size, Font=Enum.Font.GothamBold,
                TextXAlignment=Enum.TextXAlignment.Left, TextWrapped=true}, parent)
        end
        local heading = label(page, "Profil", 22, true)
        heading.Size = UDim2.new(1, 0, 0, 38)
        heading.LayoutOrder = 0
        local account = game:GetService("Players").LocalPlayer
        local identity = make("Frame", {BackgroundColor3=CHLISE_UI.Panel,
            BorderSizePixel=0, Size=UDim2.new(1, 0, 0, 116), LayoutOrder=1}, page)
        make("UICorner", {CornerRadius=UDim.new(0, 10)}, identity)
        make("UIStroke", {Color=CHLISE_UI.Orange, Thickness=1, ApplyStrokeMode=Enum.ApplyStrokeMode.Border}, identity)
        local avatar = make("ImageLabel", {BackgroundColor3=CHLISE_UI.Surface,
            BorderSizePixel=0, Position=UDim2.fromOffset(16, 22), Size=UDim2.fromOffset(64, 64),
            Image="rbxthumb://type=AvatarHeadShot&id=" .. account.UserId .. "&w=150&h=150"}, identity)
        make("UICorner", {CornerRadius=UDim.new(1, 0)}, avatar)
        local name = label(identity, account.DisplayName, 19, true)
        name.Position = UDim2.fromOffset(96, 14)
        name.Size = UDim2.new(1, -112, 0, 30)
        name.TextWrapped = false
        name.TextTruncate = Enum.TextTruncate.AtEnd
        local username = label(identity, "@" .. account.Name, 13, false)
        username.Position = UDim2.fromOffset(96, 43)
        username.Size = UDim2.new(1, -112, 0, 22)
        username.TextColor3 = muted
        username.TextWrapped = false
        username.TextTruncate = Enum.TextTruncate.AtEnd
        local badge = make("TextLabel", {Position=UDim2.fromOffset(96, 76),
            Size=UDim2.fromOffset(96, 24), BackgroundColor3=red, BorderSizePixel=0,
            Text="FREE", TextColor3=white, TextSize=12, Font=Enum.Font.GothamBold}, identity)
        make("UICorner", {CornerRadius=UDim.new(1, 0)}, badge)
        local details = make("Frame", {BackgroundColor3=CHLISE_UI.Panel, BorderSizePixel=0, Size=UDim2.new(1, 0, 0, 0),
            AutomaticSize=Enum.AutomaticSize.Y, LayoutOrder=2}, page)
        make("UICorner", {CornerRadius=UDim.new(0, 10)}, details)
        make("UIStroke", {Color=CHLISE_UI.Outline, Thickness=1, ApplyStrokeMode=Enum.ApplyStrokeMode.Border}, details)
        make("UIListLayout", {SortOrder=Enum.SortOrder.LayoutOrder}, details)
        local section = {order=0}
        function section:Paragraph(info)
            self.order += 1
            local row = make("Frame", {BackgroundTransparency=1, Size=UDim2.new(1, 0, 0, 48),
                LayoutOrder=self.order}, details)
            local left = label(row, info.Title, 14, false)
            left.Position = UDim2.new(0, 14, 0, 12)
            left.Size = UDim2.new(0.43, -14, 0, 0)
            left.AutomaticSize = Enum.AutomaticSize.Y
            left.TextColor3 = muted
            local right = label(row, info.Desc, 14, true)
            right.Position = UDim2.new(0.43, 6, 0, 12)
            right.Size = UDim2.new(0.57, -20, 0, 0)
            right.AutomaticSize = Enum.AutomaticSize.Y
            if info.Title=="Status" then right.TextColor3=CHLISE_UI.Text end
            local function measure()
                local scale=Window.UIElements.Scale and Window.UIElements.Scale.Scale or 1
                row.Size=UDim2.new(1, 0, 0, math.max(left.AbsoluteSize.Y/scale, right.AbsoluteSize.Y/scale, 22)+24)
            end
            left:GetPropertyChangedSignal("AbsoluteSize"):Connect(measure)
            right:GetPropertyChangedSignal("AbsoluteSize"):Connect(measure)
            measure()
            make("Frame", {BackgroundColor3=CHLISE_UI.Outline, BorderSizePixel=0,
                Position=UDim2.new(0, 14, 1, -1), Size=UDim2.new(1, -28, 0, 0.5)}, row)
            return right
        end
        function section:Button(info)
            local button=make("TextButton", {Size=UDim2.new(1, 0, 0, 44), LayoutOrder=3,
                BackgroundColor3=CHLISE_UI.Panel, BorderSizePixel=0,
                Text=info.Title, TextColor3=white, Font=Enum.Font.GothamBold, TextSize=14}, page)
            make("UICorner", {CornerRadius=UDim.new(0, 9)}, button)
            make("UIStroke", {Color=red, Thickness=1, ApplyStrokeMode=Enum.ApplyStrokeMode.Border}, button)
            button.Activated:Connect(info.Callback)
        end
        section:Paragraph({Title="Status", Desc="Free"})
        section:Paragraph({Title="Paket", Desc="Free"})
        section:Paragraph({Title="Akses", Desc="Tanpa key"})
        section:Button({Title="Salin Link Discord", Callback=function()
            local copy = setclipboard or toclipboard
            if type(copy) == "function" then pcall(copy, "https://discord.gg/2ZRdXUKf8") end
        end})
        env.ChliseeProfileTab = tab
    end)
    if not profileOK then warn("[Chlisee Hub] Profile:", profileError) end
end


_CHLHelpers.notifyStep("Window ChliseHub", true)

-- v1.0.170: ONE notification style for the whole hub (ChliseUI toast).
-- Kind: "info" | "step" | "ok" | "warn" | "error". Same text within 1.5 s
-- is shown once. Every toast is also printed as [NOTIF].
env.ChliseHubNotifyLast={}
env.ChliseHubNotify=function(title,content,kind,duration)
    local key=tostring(title).."|"..tostring(content)
    local now=os.clock()
    if (env.ChliseHubNotifyLast[key] or 0)>now then return end
    env.ChliseHubNotifyLast[key]=now+1.5
    print("[NOTIF]",kind or "info","|",tostring(title),"|",tostring(content))
    pcall(function()
        WindUI:Notify({Title=tostring(title),Content=tostring(content or ""),
            Kind=kind or "info",Duration=duration or 3})
    end)
end
-- Activity: one toast when the work of a feature CHANGES (not per tick).
env.ChliseHubActivityNow={}
env.ChliseHubActivityAt={}
env.ChliseHubActivity=function(feature,key,text,kind)
    if env.ChliseHubActivityNotify==false then return end
    if env.ChliseHubActivityNow[feature]==key then return end
    env.ChliseHubActivityNow[feature]=key
    if key==nil then return end
    local now=os.clock()
    local waitLeft=1.2-(now-(env.ChliseHubActivityAt[feature] or -10))
    if waitLeft>0 then
        task.delay(waitLeft,function()
            if env.ChliseHubActivityNow[feature]==key then
                env.ChliseHubActivityAt[feature]=os.clock()
                env.ChliseHubNotify(feature,text or key,kind or "step",3)
            end
        end)
        return
    end
    env.ChliseHubActivityAt[feature]=now
    env.ChliseHubNotify(feature,text or key,kind or "step",3)
end
-- Status-text features: activity = text before the first "|" (numbers
-- removed), so "Placed 12" -> "Placed 13" is the same activity.
env.ChliseHubActivityText=function(feature,text)
    text=tostring(text or "")
    local head=(text:match("^([^|]*)") or text):gsub("[%d%.,%-]+",""):gsub("%s+"," ")
    head=head:match("^%s*(.-)%s*$")
    if head=="" then return end
    local kind=(head:find("OFF",1,true) or head:find("STOP",1,true)) and "warn"
        or ((head:find("ERROR",1,true) or head:lower():find("gagal",1,true)) and "error") or "step"
    env.ChliseHubActivity(feature,head,text,kind)
end

-- Keep the original floating CH button, but don't let a
-- button-configuration failure prevent the window from opening.
local okButton, buttonError = pcall(function()
    Window:EditOpenButton({
        Title = "CH",
        Icon = "grid-3x3",
        CornerRadius = UDim.new(1, 0),
        StrokeThickness = 2,
        Color = ColorSequence.new(CHLISE_UI.OrangeDeep, CHLISE_UI.OrangeBright),
        OnlyMobile = false,
        Enabled = true,
        Draggable = true
    })
end)

_CHLHelpers.notifyStep("Tombol CH", okButton, okButton and nil or tostring(buttonError))

-- V68: Create sidebar tab early so later PNB initialization errors
-- cannot prevent the Posisi tab itself from appearing.
do -- Keep mobile Luau register pressure low.
    local pnbTabOK, pnbTabOrError = pcall(function()
        return Window:Tab({Title="PNB", Icon="grid-3x3"})
    end)
    if not pnbTabOK or not pnbTabOrError then
        _CHLHelpers.notifyStep("Tab PNB", false, tostring(pnbTabOrError))
        return
    end
    env.ChliseHubPNBTab = pnbTabOrError
    local positionsTabOK, positionsTabOrError = pcall(function()
        return Window:Tab({Title="Posisi", Icon="map-pin"})
    end)
    if positionsTabOK and positionsTabOrError then
        env.ChliseHubPositionsTab = positionsTabOrError
        _CHLHelpers.notifyStep("Tab Posisi", true)
    else
        env.ChliseHubPositionsTab = nil
        _CHLHelpers.notifyStep("Tab Posisi", false, tostring(positionsTabOrError))
    end
end

print("[ChliseHub V68] WindUI configured without SetParent")

-- GrowBlox keeps world.name, fg and the player state CACHED after LeaveWorld.
-- The 2026-11-18 standalone test verified the actual exit signal:
-- PlayerGui.MenuGui.WorldPicker.Visible becomes true at the world picker.
-- Use this stable UI path rather than relying on stale world references.
 function _CHLHelpers.worldPickerVisible()
    local menuGui=playerGui and playerGui:FindFirstChild("MenuGui")
    if not menuGui or (menuGui:IsA("ScreenGui") and not menuGui.Enabled) then
        return false
    end
    local picker=menuGui:FindFirstChild("WorldPicker")
    return picker~=nil and picker:IsA("GuiObject") and picker.Visible==true
end
env.ChliseHubWorldPickerVisible=_CHLHelpers.worldPickerVisible

--==================================================
-- V68 PENJAGA: world-only detection, native pause & guarded return.
-- All existing PNB toggles and grids stay selected when suspended.
--==================================================
do
    env.ChliseHubGuardGeneration = (env.ChliseHubGuardGeneration or 0) + 1
    local gen = env.ChliseHubGuardGeneration
    function _CHLHelpers.guardPreferences()
        local g=config.Guard
        return {enabled=g.enabled==true,
            who=g.who=="Semua pemain" and "Semua pemain" or "Staff (Mod/Dev)",
            action=g.action=="Respawn Sekali" and "Respawn Sekali" or (g.action=="Keluar world" and "Keluar world" or "Pause"),
            autoResume=g.autoResume~=false,
            calmSeconds=math.clamp(math.floor(tonumber(g.calmSeconds) or 5),2,60),
            backSeconds=math.clamp(math.floor(tonumber(g.backSeconds) or 60),20,600)}
    end
    function _CHLHelpers.saveGuardPreferences(enabled,who,action,autoResume,calmSeconds,backSeconds)
        config.Guard={enabled=enabled==true,who=who,action=action,
            autoResume=autoResume,calmSeconds=calmSeconds,backSeconds=backSeconds}
        config.save(true)
    end
    local savedGuard=_CHLHelpers.guardPreferences()
    local on, mode, who, action = false, "idle", savedGuard.who, savedGuard.action
    local autoResume, calmSeconds, backSeconds = savedGuard.autoResume, savedGuard.calmSeconds, savedGuard.backSeconds
    local preferencesReady=false
    local function savePreferences(enabled)
        if not preferencesReady then return end
        _CHLHelpers.saveGuardPreferences(enabled==nil and on or enabled,
            who,action,autoResume,calmSeconds,backSeconds)
    end
    local allowed, alerted = {}, {}
    local currentWorld, backAt, safeAt = "", 0, nil
    local exitSeen,returnStarted,returnAttempts=false,0,0
    local others, roles, menu, lastScan, statusLabel = nil,nil,nil,-20,nil
    local respawnPolicy=(function()
local P={}
function P.step(state,key,players,threats,respawn)
 if state.key~=key then state.key=key;state.seen={};state.status=nil end
 local seen=state.seen
 local visible={};for _,p in ipairs(players)do visible[p.id]=true end
 for id in pairs(seen)do if not visible[id]then seen[id]=nil end end
 local fresh={}
 for _,p in ipairs(threats)do if not seen[p.id]then fresh[#fresh+1]=p;seen[p.id]=true end end
 if #fresh==0 then return nil end
 local ok,accepted,why=pcall(respawn,fresh)
 if not ok then return false,tostring(accepted),fresh end
 return accepted~=false,why,fresh
end
return P

    end)()
    local respawnState={}
    function _CHLHelpers.guardRespawn()
        local request=(function()
return function(d)
 local s=d.state()
 if not s or s.active==false or d.picker()then return false,'World atau karakter belum siap'end
 if s.dead then return false,'Karakter sedang respawn; deteksi dicatat'end
 local fn
 if d.binding and d.binding.context.world==d.world then
  local n=0
  for _,value in pairs(d.binding.globals)do
   if type(value)=='function'and d.source(value)==d.binding.source and d.params(value)==0 then
    local deadAt,deadSince,scream=false,false,false
    for _,c in pairs(d.constants(value))do deadAt=deadAt or c=='deadAt';deadSince=deadSince or c=='deadSince';scream=scream or c=='male_scream'end
    if deadAt and deadSince and scream then fn=value;n+=1 end
   end
  end
  if n~=1 then return false,'Fungsi respawn Growlock belum terverifikasi'end
 else
  if type(d.read)~='function'then return false,'Pembaca state respawn tidak tersedia'end
  local ok,roots=pcall(d.read,d.stateFn)
  if ok and type(roots)=='table'then
   for _,root in pairs(roots)do
    if type(root)=='table'and rawget(root,'world')==d.world and type(rawget(root,'die'))=='function'then fn=root.die;break end
   end
  end
  if not fn then return false,'Fungsi respawn Growblox belum tersedia'end
 end
 local ok,why=pcall(fn)
 if not ok then return false,tostring(why)end
 return true
end

        end)()
        return request({state=_CHLHelpers.getState,picker=_CHLHelpers.worldPickerVisible,world=world,stateFn=refs.state,
            binding=env.ChliseHubGrowlockNative,
            read=(debug and debug.getupvalues) or getupvalues,
            source=function(fn)return debug.info(fn,'s')end,
            params=function(fn)return debug.info(fn,'a')end,
            constants=function(fn)return debug.getconstants(fn)end})
    end
    local function live() return env.ChliseHubGuardGeneration==gen end
    local function status(text)
        env.ChliseHubActivityText("Penjaga",text)
        if statusLabel then pcall(function() statusLabel:SetDesc(text) end) end
    end
    local function report(text)
        print("[CHLISE GUARD]",text)
        status(text)
    end
    local function scan()
        if os.clock()-lastScan<5 then return end
        lastScan=os.clock()
        if not roles then
            local shared=game:GetService("ReplicatedStorage"):FindFirstChild("Shared")
            local module=shared and shared:FindFirstChild("Roles")
            if module then
                local ok,object=pcall(require,module)
                if ok and type(object)=="table"
                    and type(rawget(object,"isDeveloper"))=="function"
                    and type(rawget(object,"isModerator"))=="function" then
                    roles=object
                    report("Roles module terhubung")
                end
            end
        end
        -- Keep the last valid runtime refs; do not scan the GC every 5 s
        -- once Roles, player list and world menu are already available.
        if roles and others and menu then return end
        if type(getgc)~="function" then return end
        local ok,items=pcall(getgc,true)
        if not ok or type(items)~="table" then return end
        local roleCandidate,roleMatches=nil,0
        for _,v in pairs(items) do
            if type(v)=="table" then
                if not roles
                    and type(rawget(v,"isDeveloper"))=="function"
                    and type(rawget(v,"isModerator"))=="function" then
                    roleMatches+=1
                    roleCandidate=v
                end
                if not others and type(rawget(v,"list"))=="function"
                    and type(rawget(v,"where"))=="function"
                    and type(rawget(v,"playerAt"))=="function" then others=v end
                if not menu and type(rawget(v,"openPicker"))=="function"
                    and type(rawget(v,"enter"))=="function" then menu=v end
            end
        end
        -- One verified scanner candidate; reject ambiguous candidates.
        if not roles and roleMatches==1 then
            roles=roleCandidate
            report("Roles runtime terhubung (getgc)")
        elseif not roles and roleMatches>1 then
            report("Roles runtime ambigu | "..roleMatches.." kandidat")
        end
    end
    local function roleOf(id)
        if not roles then return nil end
        if type(roles.isDeveloper)=="function" then
            local ok,v=pcall(roles.isDeveloper,id)
            if ok and v then return "Developer" end
        end
        if type(roles.isModerator)=="function" then
            local ok,v=pcall(roles.isModerator,id)
            if ok and v then return "Moderator" end
        end
        return nil
    end
    local function worldPlayers()
        if not others or type(rawget(others,"list"))~="function" then return nil end
        local ok,list=pcall(others.list)
        if not ok or type(list)~="table" then return nil end
        local result={}
        for _,p in pairs(list) do
            if type(p)=="table" then
                local id=tonumber(p[1] or p.userId)
                if id and id~=player.UserId then
                    result[#result+1]={id=id,name=tostring(p[2] or p.name or id),role=roleOf(id)}
                end
            end
        end
        return result
    end
    local function threats(players)
        local result={}
        for _,p in ipairs(players) do
            if p.role or (who=="Semua pemain" and not allowed[p.id]) then
                result[#result+1]=p
            end
        end
        return result
    end
    local function names(players)
        local result={}
        for i,p in ipairs(players) do
            if i>4 then result[#result+1]="+"..(#players-i+1).." lagi";break end
            result[#result+1]=p.name.." ("..(p.role or "pemain")..")"
        end
        return table.concat(result,", ")
    end
    local function worldName()
        local value=rawget(world,"name")
        return type(value)=="string" and value or ""
    end
    local function hold(reason)
        guardPaused=true
        local runtime=env.ChliseHubDropRuntime
        if runtime and type(runtime.hold)=="function" then pcall(runtime.hold) end
        report(reason)
    end
    local function release()
        guardPaused=false
        mode="idle";safeAt=nil
        report("Aman | aktivitas sebelumnya dilanjutkan")
    end
    local function leave()
        if menu and type(rawget(menu,"openPicker"))=="function" then
            local ok,result=pcall(menu.openPicker)
            if ok and result~=false then return true end
        end
        if type(rawget(world,"call"))=="function" then
            local ok,result=pcall(world.call,"LeaveWorld")
            if ok and result~=false then return true end
        end
        return false
    end
    local function enter(target)
        return env.ChliseHubReturnCore.enter(target,world,menu)
    end
    env.ChliseHubReturnCore.setHints(world,menu)
    local function startMonitor(value)
        on=value
        table.clear(allowed);table.clear(alerted);table.clear(respawnState)
        mode="idle";safeAt=nil
        exitSeen=false;returnStarted=0;returnAttempts=0
        if not value then
            guardPaused=false
            report("Penjaga OFF")
            return
        end
        scan()
        local already=worldPlayers()
        if already then
            for _,p in ipairs(already) do
                if not p.role then allowed[p.id]=true end
            end
            if who=="Staff (Mod/Dev)" and not roles then
                hold("Modul Roles belum ditemukan; deteksi staff belum siap")
            else
                release()
            end
        else
            hold("Daftar pemain world belum siap; aktivitas dijeda")
        end
    end

    env.ChliseHubGuardRuntime={stop=function() startMonitor(false) end,
        running=function() return on end,
        setEnabled=function(value)
            startMonitor(value==true)
            savePreferences(value==true)
        end}
    local okTab, tab=pcall(function()
        return Window:Tab({Title="Penjaga",Icon="shield"})
    end)
    if not okTab or not tab then
        warn("[CHLISE GUARD] Gagal buat tab Penjaga:",tostring(tab))
        tab=Window:Tab({Title="Penjaga"})
    end
    print("[CHLISE GUARD] Tab registered early")
    local controls=tab:Section({Title="Kontrol",Box=true,Opened=true})
    statusLabel=controls:Paragraph({Title="Status Penjaga",Desc="OFF"})
    controls:Toggle({Title="Aktifkan Penjaga",Desc="Deteksi pemain per 0,5 detik",
        Value=savedGuard.enabled,Callback=function(v)
            startMonitor(v==true)
            savePreferences(v==true)
        end})
    controls:Dropdown({Title="Yang dideteksi",
        Desc="Pemain yang sudah ada saat ON diabaikan; staff tidak",
        Values={"Staff (Mod/Dev)","Semua pemain"},Value=who,
        Callback=function(v) who=v;savePreferences() end})
    local responses=tab:Section({Title="Aksi saat terdeteksi",Box=true,Opened=true})
    responses:Dropdown({Title="Aksi",
        Desc="Jeda, keluar world, atau respawn satu kali per pemain yang masuk",
        Values={"Pause","Keluar world","Respawn Sekali"},Value=action,
        Callback=function(v) action=v;table.clear(respawnState);savePreferences() end})
    responses:Toggle({Title="Auto Resume",
        Desc="Lanjutkan aktivitas yang masih ON setelah aman",
        Value=autoResume,Callback=function(v) autoResume=v;savePreferences() end})
    local timing=tab:Section({Title="Waktu",Box=true,Opened=false})
    timing:Slider({Title="Tunggu aman (detik)",Value={Min=2,Max=60,Default=calmSeconds},
        Step=1,Callback=function(v) calmSeconds=math.floor(v);savePreferences() end})
    timing:Slider({Title="Masuk world lagi (detik)",Value={Min=20,Max=600,Default=backSeconds},
        Step=5,Callback=function(v) backSeconds=math.floor(v);savePreferences() end})
    local more=tab:Section({Title="Lainnya",Box=true,Opened=false})
    more:Button({Title="Abaikan pemain sekarang",
        Desc="Whitelist pemain biasa saja (bukan staff)",
        Callback=function()
            local list=worldPlayers()
            if not list then report("Daftar pemain belum tersedia");return end
            local count=0
            for _,p in ipairs(list) do
                if not p.role then allowed[p.id]=true;count+=1 end
            end
            report("Diabaikan: "..count.." pemain biasa")
        end})
    more:Button({Title="Batalkan Auto Resume",
        Desc="Tetap berhenti sampai Penjaga dimatikan",
        Callback=function()
            autoResume=false
            savePreferences()
            if mode=="away" then mode="out" end
            report("Auto Resume dibatalkan")
        end})

    task.spawn(function()
        while live() do
            task.wait(0.5)
            if not live() then break end
            if not on then continue end
            local ok,err=pcall(function()
                scan()
                if mode=="out" then
                    status("Keluar world | Auto Resume mati")
                    return
                end
                if mode=="away" then
                    if _CHLHelpers.worldPickerVisible() then exitSeen=true end
                    if os.clock()<backAt then
                        status("Di luar world | masuk lagi dalam "..math.ceil(backAt-os.clock()).." detik")
                        return
                    end
                    if not exitSeen then
                        -- The leave command may be a no-op; don't send a
                        -- blind Enter while still in the original world.
                        backAt=os.clock()+3
                        report("Menunggu WorldPicker setelah Leave | cek menu")
                        return
                    end
                    if not enter(currentWorld) then
                        returnAttempts+=1
                        backAt=os.clock()+math.min(30,3+returnAttempts*3)
                        report("Masuk world gagal "..returnAttempts..
                            "x | retry "..math.ceil(backAt-os.clock()).."s")
                        return
                    end
                    mode="verify";returnStarted=os.clock();safeAt=nil
                    report("Enter "..currentWorld.." terkirim | cek WorldPicker tutup")
                    return
                end
                if mode=="verify" then
                    local state=_CHLHelpers.getState()
                    local ready=currentWorld~="" and worldName()==currentWorld
                        and state and state.dead~=true and state.active~=false
                        and type(rawget(world,"fg"))=="table"
                        and type(rawget(world,"bg"))=="table"
                        and not _CHLHelpers.worldPickerVisible()
                    if ready and exitSeen then
                        safeAt=safeAt or os.clock()
                        if os.clock()-safeAt>=1.5 then
                            mode="pause";safeAt=nil
                            returnAttempts=0
                            others=nil;lastScan=-20;scan()
                            report("World "..currentWorld..
                                " masuk lagi | verifikasi pemain aman")
                        end
                        return
                    end
                    safeAt=nil
                    if os.clock()-returnStarted>=12 then
                        returnAttempts+=1
                        backAt=os.clock()+math.min(30,3+returnAttempts*3)
                        mode="away"
                        report("Enter belum terverifikasi | retry "..
                            math.ceil(backAt-os.clock()).."s")
                    else
                        status("Menunggu WorldPicker tertutup dan player siap")
                    end
                    return
                end
                local list=worldPlayers()
                if not list then
                    guardPaused=true
                    status("Data pemain belum valid | aktivitas dijeda")
                    return
                end
                if who=="Staff (Mod/Dev)" and not roles then
                    guardPaused=true
                    status("Modul Roles tidak tersedia | aktivitas dijeda")
                    return
                end
                local visible={}
                for _,p in ipairs(list) do visible[p.id]=true end
                for id in pairs(alerted) do
                    if not visible[id] then alerted[id]=nil end
                end
                local bad=threats(list)
                if action=="Respawn Sekali" then
                    local fired,why=respawnPolicy.step(respawnState,worldName()..":"..tostring(rawget(world,"fg")),list,bad,function(fresh)
                        currentWorld=worldName();safeAt=nil;mode="pause"
                        hold("Terdeteksi: "..names(fresh).." | respawn sekali")
                        return _CHLHelpers.guardRespawn()
                    end)
                    if #bad>0 then
                        guardPaused=true;safeAt=nil;mode="pause"
                        if fired~=nil then
                            respawnState.status=fired and "Respawn dipicu satu kali; menunggu world aman" or ("Respawn belum dipicu: "..tostring(why))
                            report(respawnState.status)
                        else status((respawnState.status or "Respawn Sekali | Dijeda").." | "..names(bad)) end
                        return
                    end
                end
                if #bad>0 then
                    safeAt=nil
                    if mode=="idle" then
                        currentWorld=worldName()
                        hold("Terdeteksi: "..names(bad).." | dijeda")
                        if action=="Keluar world" then
                            exitSeen=false;returnAttempts=0
                            if leave() then
                                backAt=os.clock()+backSeconds
                                mode=autoResume and "away" or "out"
                                report("Keluar world "..currentWorld..
                                    " | Auto Return "..(autoResume and ("ON "..backSeconds.."s") or "OFF"))
                            else
                                mode="pause"
                                report("Gagal keluar world | tetap Pause")
                            end
                        else mode="pause" end
                    else
                        status("Dijeda: "..names(bad))
                    end
                    for _,p in ipairs(bad) do alerted[p.id]=true end
                    return
                end
                if guardPaused or mode=="pause" then
                    safeAt=safeAt or os.clock()
                    local remaining=calmSeconds-(os.clock()-safeAt)
                    if remaining>0 then
                        status("Aman | lanjut dalam "..math.ceil(remaining).." detik")
                    elseif autoResume then
                        release()
                    else
                        status("Aman | Auto Resume mati; tetap dijeda")
                    end
                else
                    status("Aman | monitoring aktif")
                end
            end)
            if not ok then
                guardPaused=true
                status("Penjaga error | aktivitas dijeda")
                warn("[CHLISE GUARD]",err)
            end
        end
    end)
    preferencesReady=true
    if savedGuard.enabled then startMonitor(true) end
    print("[CHLISE GUARD] Tab Penjaga siap | Pause / Leave / Resume")
end



--==================================================
-- 6. GRID POPUP
--==================================================

 function _CHLHelpers.make(class, props, parent)
    local object = Instance.new(class)

    for k, v in pairs(props) do
        object[k] = v
    end

    object.Parent = parent
    return object
end

-- Shared responsive sizing for every 5x5 modal. Scale the entire
-- existing grid (including footer controls) so hitboxes and spacing remain
-- aligned on portrait/landscape phones without changing tile order.
 function _CHLHelpers.responsiveGridPopup(gui,window,baseW,baseH)
    local scale=Instance.new("UIScale")
    scale.Name="ChliseResponsiveGridScale"
    scale.Scale=1
    scale.Parent=window
    local input=game:GetService("UserInputService")
    if input.TouchEnabled then window.Draggable=false end
    local lastW,lastH=nil,nil
    local function resize()
        local camera=workspace.CurrentCamera
        if not camera then return end
        local viewport=camera.ViewportSize
        local vw,vh=viewport.X,viewport.Y
        if vw<=0 or vh<=0 or (vw==lastW and vh==lastH) then return end
        lastW,lastH=vw,vh
        -- 16px outer margin on both sides; allowance for mobile top/bottom.
        local marginX=math.min(18,math.max(8,vw*0.035))
        local marginY=math.min(32,math.max(12,vh*0.055))
        scale.Scale=math.min(1,(vw-2*marginX)/baseW,
            (vh-2*marginY)/baseH)
        -- Re-center a previously dragged window after rotation.
        window.Position=UDim2.fromScale(0.5,0.5)
    end
    resize()
    local cameraConnection=nil
    local camera=workspace.CurrentCamera
    if camera then
        cameraConnection=camera:GetPropertyChangedSignal("ViewportSize"):Connect(resize)
    end
    local cameraChanged=workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
        if cameraConnection then cameraConnection:Disconnect() end
        local current=workspace.CurrentCamera
        if current then
            cameraConnection=current:GetPropertyChangedSignal("ViewportSize"):Connect(resize)
        end
        lastW,lastH=nil,nil
        resize()
    end)
    local enabledChanged=gui:GetPropertyChangedSignal("Enabled"):Connect(function()
        if gui.Enabled then lastW,lastH=nil,nil;resize() end
    end)
    gui.Destroying:Connect(function()
        if cameraConnection then cameraConnection:Disconnect() end
        cameraChanged:Disconnect()
        enabledChanged:Disconnect()
    end)
end

local uiParent = playerGui

if type(gethui) == "function" then
    local ok, result = pcall(gethui)

    if ok and typeof(result) == "Instance" then
        uiParent = result
    end
end

local popup = _CHLHelpers.make("ScreenGui", {
    Name = "ChliseHubGridV8",
    ResetOnSpawn = false,
    IgnoreGuiInset = true,
    DisplayOrder = 100000,
    ZIndexBehavior = Enum.ZIndexBehavior.Global,
    Enabled = false
}, uiParent)

env.ChliseHubGridUI = popup

local frame = _CHLHelpers.make("Frame", {
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(0.5, 0.5),
    Size = UDim2.fromOffset(320, 400),
    BackgroundColor3 = CHLISE_UI.Panel,
    BorderSizePixel = 0,
    ZIndex = 100,
    Active = true,
    Draggable = true
}, popup)

_CHLHelpers.make("UICorner", {
    CornerRadius = UDim.new(0, 12)
}, frame)

_CHLHelpers.make("UIStroke", {
    Color = CHLISE_UI.Outline,
    Thickness = 1
}, frame)
_CHLHelpers.responsiveGridPopup(popup,frame,320,400)

_CHLHelpers.make("TextLabel", {
    Position = UDim2.fromOffset(16, 10),
    Size = UDim2.fromOffset(288, 30),
    BackgroundTransparency = 1,
    Text = "CHLISEHUB | AUTO PLACE GRID",
    TextColor3 = CHLISE_UI.Text,
    Font = Enum.Font.GothamBold,
    TextSize = 16,
    ZIndex = 101
}, frame)

_CHLHelpers.make("TextLabel", {
    Position = UDim2.fromOffset(15, 43),
    Size = UDim2.fromOffset(290, 20),
    BackgroundTransparency = 1,
    Text = "5x5 mengikuti karakter | C = karakter",
    TextColor3 = CHLISE_UI.Text,
    Font = Enum.Font.GothamBold,
    TextSize = 12,
    ZIndex = 101
}, frame)

local gridFrame = _CHLHelpers.make("Frame", {
    Position = UDim2.fromOffset(26, 73),
    Size = UDim2.fromOffset(268, 268),
    BackgroundTransparency = 1,
    ZIndex = 101
}, frame)

_CHLHelpers.make("UIGridLayout", {
    CellSize = UDim2.fromOffset(50, 50),
    CellPadding = UDim2.fromOffset(4, 4),
    SortOrder = Enum.SortOrder.LayoutOrder
}, gridFrame)

local cells = {}

local function key(dx, dy)
    return dx .. "," .. dy
end

-- The anchor follows the player's tile. Fractional player movements
-- never change it; crossing into a NEW tile changes the target locations.
 function _CHLHelpers.chooseGridAnchor()
    local s = _CHLHelpers.getState()
    if not s then return false end
    local px, py = math.floor(s.x), math.floor(s.y - 0.475)
    local worldKey = refs.worldKey()
    local changed = not gridAnchor
        or gridAnchorWorld ~= worldKey
        or gridAnchor.x ~= px or gridAnchor.y ~= py
    if changed then
        gridAnchor = {x = px, y = py}
        gridAnchorWorld = worldKey
        print("[PLACE GRID FOLLOW PLAYER]", px, py)
    end
    return true, changed
end

 function _CHLHelpers.selectedTileSnapshot()
    if not _CHLHelpers.chooseGridAnchor() then return nil, nil end
    local tiles, lookup = {}, {}
    for _, offset in pairs(selectedOffsets) do
        local tx = gridAnchor.x + offset.dx
        local ty = gridAnchor.y + offset.dy
        tiles[#tiles + 1] = {x = tx, y = ty}
        lookup[key(tx, ty)] = true
    end
    table.sort(tiles, function(a, b)
        return a.y == b.y and a.x < b.x or a.y < b.y
    end)
    return tiles, lookup
end

 function _CHLHelpers.savePlacePreset()
    if not _CHLHelpers.chooseGridAnchor() then return end
    local offsets = {}
    for _, o in pairs(selectedOffsets) do
        offsets[#offsets+1] = {dx = o.dx, dy = o.dy}
    end
    table.sort(offsets, function(a,b)
        return a.dy == b.dy and a.dx < b.dx or a.dy < b.dy
    end)
    -- Anchor included for compatibility with the existing Copy-to-Break button.
    -- It is NOT used to lock Auto Place targets.
    savedPlaceGrid = {
        anchor = {x = gridAnchor.x, y = gridAnchor.y},
        offsets = offsets,
        relative = true
    }
    env.ChliseHubSavedPlaceGrid = savedPlaceGrid
    env.ChliseHubPlaceOffsets = offsets
    print("[PLACE GRID PRESET] Saved relative offsets", #offsets,
        "current player tile", gridAnchor.x, gridAnchor.y)
end

 function _CHLHelpers.publishSelectedTiles()
    local tiles = _CHLHelpers.selectedTileSnapshot()
    env.ChliseHubGridTiles = tiles or {}
    print("[GRID] Selected", #env.ChliseHubGridTiles,
        "relative targets from player tile",
        gridAnchor and gridAnchor.x or "nil",
        gridAnchor and gridAnchor.y or "nil")
    for _, tile in ipairs(env.ChliseHubGridTiles) do
        print("[GRID TILE]", tile.x, tile.y)
    end
end

 function _CHLHelpers.refreshGrid()
    -- V62: same selection UI logic as Break; tile occupancy does not
    -- affect whether a tile can be selected.
    for _, cell in ipairs(cells) do
        local chosen = selectedOffsets[key(cell.dx, cell.dy)]
        if cell.dx == 0 and cell.dy == 0 then
            cell.button.Text = "C"
            cell.button.BackgroundColor3 = CHLISE_UI.GridCenter
        elseif chosen then
            cell.button.Text = "X"
            cell.button.BackgroundColor3 = CHLISE_UI.GridSelected
        else
            cell.button.Text = "-"
            cell.button.BackgroundColor3 = CHLISE_UI.GridIdle
        end
    end
end

for dy = -2, 2 do
    for dx = -2, 2 do
        local b = _CHLHelpers.make("TextButton", {
            LayoutOrder = (dy + 2) * 5 + dx + 3,
            BackgroundColor3 =
                CHLISE_UI.GridIdle,
            BorderSizePixel = 0,
            Text = "-",
            TextColor3 = CHLISE_UI.Text,
            Font = Enum.Font.GothamBold,
            TextSize = 18,
            ZIndex = 102
        }, gridFrame)

        _CHLHelpers.make("UICorner", {
            CornerRadius = UDim.new(0, 6)
        }, b)

        local cell = {
            dx = dx,
            dy = dy,
            button = b
        }

        table.insert(cells, cell)

        b.MouseButton1Click:Connect(function()
            if running or (dx == 0 and dy == 0) then
                return
            end

            local k = key(dx, dy)

            if selectedOffsets[k] then
                selectedOffsets[k] = nil
            else
                selectedOffsets[k] = {
                    dx = dx,
                    dy = dy
                }
            end

            _CHLHelpers.refreshGrid()
        end)
    end
end

 function _CHLHelpers.modalButton(text, x, callback)
    local b = _CHLHelpers.make("TextButton", {
        Position = UDim2.fromOffset(x, 351),
        Size = UDim2.fromOffset(135, 34),
        BackgroundColor3 =
            CHLISE_UI.OrangeDeep,
        BorderSizePixel = 0,
        Text = text,
        TextColor3 = CHLISE_UI.Text,
        Font = Enum.Font.GothamBold,
        TextSize = 12,
        ZIndex = 103
    }, frame)

    _CHLHelpers.make("UICorner", {
        CornerRadius = UDim.new(0, 6)
    }, b)

    b.MouseButton1Click:Connect(callback)
end

_CHLHelpers.modalButton("BERSIHKAN", 18, function()
    if running then return end

    table.clear(selectedOffsets)
    if not _CHLHelpers.chooseGridAnchor() then
        warn("[GRID] Player position unavailable")
    end
    _CHLHelpers.publishSelectedTiles()
    _CHLHelpers.refreshGrid()
end)

_CHLHelpers.modalButton("SELESAI", 167, function()
    if running then return end
    _CHLHelpers.publishSelectedTiles()
    _CHLHelpers.savePlacePreset()
    popup.Enabled = false
end)
WindUI:StyleGridPopup(frame)

-- Restore saved Place preset from previous executions (same game session).
if _CHLHelpers.restorePlacePreset() then
    _CHLHelpers.publishSelectedTiles()
    print("[PLACE GRID PRESET] Restored")
end

--==================================================
-- 7. WINDUI CONTROLS
--==================================================

local PlaceTab = env.ChliseHubPNBTab

local PlaceBox = PlaceTab:Section({
    Title = "Auto Place",
    Box = true,
    BoxBorder = true,
    Opened = true
})

-- Inventory controls have their own function scope (Delta local-register budget).
do
    local function initializePlaceInventory()
        local dropdown
        local function itemList(force)
            local current, reason = _CHLHelpers.getGameInventory(force)
            if not current or type(current.slots) ~= "table" then
                return nil, reason or "Inventory belum tersedia"
            end
            local list, seen = {}, {}
            for _, slot in pairs(current.slots) do
                if type(slot) == "table" then
                    local id = tonumber(slot.id or slot.itemId)
                    local count = tonumber(slot.n or slot.count or slot.amount) or 0
                    local item = id and db[id]
                    if count > 0 and not seen[id] and type(item) == "table"
                        and type(item.name) == "string"
                        and not item.lock and not item.area and not item.vend
                        and not item.display and item.kind ~= "tool"
                        and item.kind ~= "cloth" and item.kind ~= "clothes"
                        and item.kind ~= "consumable" then
                        seen[id] = true
                        list[#list+1] = string.format("%s [%d]", item.name, id)
                    end
                end
            end
            -- Keep the selected target even when its current stack is empty.
            if selectedId and not seen[selectedId] and type(db[selectedId]) == "table" then
                list[#list+1] = string.format("%s [%d]", db[selectedId].name or "Item", selectedId)
            end
            table.sort(list)
            return list
        end
        local list = itemList(false) or {}
        if #list == 0 then list = {"(Inventory kosong)"} end
        selectedId = tonumber(tostring(list[1]):match("%[(%d+)%]$"))
        local defaultItemLabel = list[1]
        do
            local __c = (getgenv and getgenv() or _G).ChliseHubConfig
            local __s = __c and __c.PNB and __c.PNB.placeItemId
            if __s and db and db[__s] then
                for _, __l in ipairs(list) do
                    if tonumber(tostring(__l):match("%[(%d+)%]$")) == __s then
                        selectedId = __s
                        defaultItemLabel = __l
                        break
                    end
                end
            end
        end
        dropdown = PlaceBox:Dropdown({
            Title = "Pilih Item",
            Desc = "Item untuk Place | refresh setelah mendapat item baru",
            Values = list,
            Value = defaultItemLabel,
            SearchBarEnabled = true,
            Callback = function(value)
                local id = tonumber(tostring(value):match("%[(%d+)%]$"))
                if id and db[id] then selectedId = id; local __c = (getgenv and getgenv() or _G).ChliseHubConfig; if __c and __c.PNB then __c.PNB.placeItemId = id; if __c.AutoSave and __c.save then pcall(__c.save) end end end
            end
        })
        PlaceBox:Button({
            Title = "Refresh List Inventory",
            Desc = "Baca ulang inventory terbaru; pilihan item tetap tersimpan",
            Callback = function()
                local ok, err = pcall(function()
                    local updated, reason = itemList(true)
                    if not updated then error(reason) end
                    if #updated == 0 then updated = {"(Inventory kosong)"} end
                    local chosen
                    for _, label in ipairs(updated) do
                        if tonumber(label:match("%[(%d+)%]$")) == selectedId then
                            chosen = label
                            break
                        end
                    end
                    -- Do not automatically change the target of a running farm.
                    chosen = chosen or "(Pilih item)"
                    dropdown.Values = updated
                    dropdown:Select(chosen)
                end)
                pcall(function()
                    WindUI:Notify({
                        Title = "Inventory",
                        Content = ok and "Daftar item diperbarui" or ("Refresh gagal: "..tostring(err)),
                        Duration = 4
                    })
                end)
                if not ok then warn("[Inventory Refresh]", err) end
            end
        })
    end
    initializePlaceInventory()
end

PlaceBox:Button({
    Title = "Pilih Grid Place",
    Desc = "Klik offset 5x5 relatif karakter, lalu Selesai; mengikuti saat bergerak",

    Callback = function()
        if running then
            warn("Matikan Auto Place dahulu")
            return
        end

        if not _CHLHelpers.chooseGridAnchor() then
            warn("[GRID] Player position unavailable")
            return
        end
        _CHLHelpers.refreshGrid()
        popup.Enabled = true
    end
})

-- V50: Placement animation is always enabled; no UI toggle.
-- Arm animation is retried when renderer is unavailable.
visualEnabled = true

--==================================================
-- 8. AUTO PLACE LOOP
--==================================================

local statusLabel

local placeStatusLast=0
local placeStatusText=nil
local function setStatus(message)
    local now=os.clock()
    local frequent=string.sub(message,1,12)=="ON | Placed "
    if frequent and now-placeStatusLast<2 then return end
    if message==placeStatusText and now-placeStatusLast<5 then return end
    placeStatusLast=now
    placeStatusText=message
    print("[ChliseHub]", message)
    env.ChliseHubActivityText("Auto Place",message)
    if statusLabel then
        pcall(function() statusLabel:SetDesc(message) end)
    end
end

 function _CHLHelpers.startAuto()
    if running then return end

    local id = selectedId
    local item = id and db[id]

    if not item then
        setStatus("Pilih item dahulu")
        _CHLHelpers.resetToggle()
        return
    end

    if _CHLHelpers.selectedCount() == 0 then
        setStatus("Pilih grid dahulu")
        _CHLHelpers.resetToggle()
        return
    end

    local stockAtStart = _CHLHelpers.placeStock(id)

    if stockAtStart <= 0 then
        setStatus("Item habis")
        _CHLHelpers.resetToggle()
        return
    end

    local s = _CHLHelpers.getState()

    if not s then
        setStatus("Player unavailable")
        _CHLHelpers.resetToggle()
        return
    end

    local layer = _CHLHelpers.getLayer(id)
    local selectedTiles = _CHLHelpers.selectedTileSnapshot()
    if not selectedTiles or #selectedTiles == 0 then
        setStatus("Grid world belum disimpan; buka Pilih Grid")
        _CHLHelpers.resetToggle()
        return
    end
    _CHLHelpers.publishSelectedTiles()

    local targets = {}
    local targetOriginX, targetOriginY = nil, nil
    local function rebuildPlaceTargets()
        local tiles = _CHLHelpers.selectedTileSnapshot()
        if not tiles then return false end
        if gridAnchor.x == targetOriginX and gridAnchor.y == targetOriginY then
            return true
        end
        targetOriginX, targetOriginY = gridAnchor.x, gridAnchor.y
        targets = {}
        for _, tile in ipairs(tiles) do
            local current = _CHLHelpers.tileAt(layer, tile.x, tile.y)
            if current ~= nil then
                targets[#targets + 1] = {
                    x = tile.x, y = tile.y,
                    armed = current == 0 or current == id
                }
            end
        end
        print("[PLACE GRID MOVED]", targetOriginX, targetOriginY,
            "targets", #targets)
        -- Never reuse old world coordinates when the player moves.
        return #targets > 0
    end
    if not rebuildPlaceTargets() then
        setStatus("Target invalid")
        _CHLHelpers.resetToggle()
        return
    end

    attempts = 0

    running = true
    if breakRunning then _CHLHelpers.setPNBPhase("PLACE", "Auto Place enabled") end
    env.ChliseHubGridStop = false
    env.ChliseHubGridToken += 1

    local token = env.ChliseHubGridToken

    popup.Enabled = false

    setStatus(
        "ON | " .. item.name
        .. " | " .. placeMs .. "ms"
    )

    task.spawn(function()
        local reason = "Stopped"
        local placeOutAt = nil -- v1.0.172: out-of-stock grace timer (PNB refill)

        local okLoop, err = pcall(function()
            while _CHLHelpers.activeToken(token) do
                if selectedId ~= id and selectedId and db[selectedId] then
                    id = selectedId
                    item = db[id]
                    layer = _CHLHelpers.getLayer(id)
                    targetOriginX, targetOriginY = nil, nil
                    targets = {}
                    setStatus("Item diganti: " .. tostring(item.name) .. " | Grid tetap")
                    if breakRunning then _CHLHelpers.setPNBPhase("PLACE", "item changed") end
                end
                if dropPause or guardPaused then
                    task.wait(0.07)
                    continue
                end
                local oldX, oldY = targetOriginX, targetOriginY
                if not rebuildPlaceTargets() then
                    task.wait(CHECK_DELAY)
                else
                if breakRunning and (oldX ~= targetOriginX or oldY ~= targetOriginY) then
                    _CHLHelpers.setPNBPhase("PLACE", "player moved to another tile")
                end
                -- When Break is enabled, place only in PLACE phase.
                -- Once all selected Place tiles are filled, release Break.
                if breakRunning and pnbPhase ~= "PLACE" then
                    task.wait(CHECK_DELAY)
                else
                    local allPlaced = true
                    local allReadyForBreak = true
                    for _, target in ipairs(targets) do
                        if _CHLHelpers.tileAt(layer, target.x, target.y) ~= id then
                            allPlaced = false
                            -- Earlier Collect priority tiles are held until
                            -- pickup clears them. Only the FINAL selected
                            -- priority tile is allowed to keep Place working.
                            local held = _CHLHelpers.hasDropAtPlaceTile(target.x, target.y)
                            if held ~= true then
                                allReadyForBreak = false
                            end
                        end
                    end
                    if allReadyForBreak and breakRunning then
                        _CHLHelpers.setPNBPhase("BREAK", "Place tiles filled or temporarily held by drops")
                        task.wait(CHECK_DELAY)
                    else
                        if _CHLHelpers.placeStock(id) <= 0 and not allPlaced then
                            -- v1.0.172: in PNB the bag refills from Break
                            -- (broken tiles return to stock). Don't quit the
                            -- instant stock hits 0 mid-fill: hand over to
                            -- Break and wait a grace window, re-checking live
                            -- stock. Only turn OFF if Break can't refill in
                            -- time. Place-alone (no Break) quits at once.
                            if breakRunning then
                                if not placeOutAt then placeOutAt = os.clock() end
                                _CHLHelpers.setPNBPhase("BREAK", "stok habis -> break untuk isi ulang")
                                local wait = tonumber(env.ChliseHubPlaceRefillWait) or 15
                                if os.clock() - placeOutAt < wait then
                                    setStatus("Stok habis | tunggu Break isi ulang ("
                                        .. math.ceil(wait-(os.clock()-placeOutAt)) .. "s)")
                                    task.wait(CHECK_DELAY)
                                    continue
                                end
                                reason = "Stok habis | Break tidak mengisi ulang "..wait.."s"
                            else
                                reason = "Stok lokal habis"
                            end
                            break
                        end
                        placeOutAt = nil
                        local acted = false

                for _, target in ipairs(targets) do
                    if not _CHLHelpers.activeToken(token) or dropPause then
                        break
                    end
                    local livePos = _CHLHelpers.getState()
                    if not livePos
                        or math.floor(livePos.x) ~= targetOriginX
                        or math.floor(livePos.y - 0.475) ~= targetOriginY then
                        -- Recompute target coordinates at the start of the next loop.
                        break
                    end

                    local current = _CHLHelpers.tileAt(
                        layer,
                        target.x,
                        target.y
                    )

                    if current == id then
                        target.armed = true

                    elseif current == 0
                        and target.armed then

                        -- Do not cover any live drop, including ignored Gems.
                        local held = _CHLHelpers.hasDropAtPlaceTile(target.x, target.y)
                        if held ~= false then
                            _CHLHelpers.logPlaceDropSkip(target.x, target.y)
                            target.armed = true
                            continue
                        end
                        local now = _CHLHelpers.getState()

                        if now
                            and _CHLHelpers.inRange(
                                now,
                                target.x,
                                target.y
                            )
                            and _CHLHelpers.placeAllowed(
                                target.x,
                                target.y
                            ) then

                            target.armed = false
                            attempts += 1
                            acted = true

                            local success, result =
                                _CHLHelpers.simulatePlace(
                                    target.x,
                                    target.y,
                                    id,
                                    token
                                )

                            if not _CHLHelpers.activeToken(token) then
                                break
                            end

                            if success then
                                target.armed = true

                                setStatus(
                                    "ON | Placed "
                                    .. item.name
                                    .. " | "
                                    .. placeMs .. "ms"
                                )
                            else
                                reason = tostring(result)
                                if reason == "Tile changed" or reason == "Tile occupied" then
                                    -- Another native action changed the tile during
                                    -- the Place delay. Re-read on the next pass;
                                    -- Break/Collect keep their existing workers.
                                    target.armed = true
                                    task.wait(math.max(0.01,math.min(0.10,placeMs/1000)))
                                elseif reason == "Auto Drop pause"
                                    or reason == "Drop still present"
                                    or reason == "Drop list unavailable"
                                    or reason == "Player moved" then
                                    -- Skip/retry later; never stop Auto Place.
                                    target.armed = true
                                    if reason ~= "Player moved" then
                                        _CHLHelpers.logPlaceDropSkip(target.x, target.y)
                                    end
                                else
                                    setStatus("Place gagal: " .. reason)
                                    _CHLHelpers.stopAuto()
                                end
                            end

                            break
                        end

                    elseif current ~= 0 then
                        target.armed = false
                    end
                end

                        if not acted then
                            task.wait(CHECK_DELAY)
                        end
                    end
                end
                end -- valid player-relative targets
            end
        end)

        running = false

        if env.ChliseHubGridToken == token then
            env.ChliseHubGridStop = true
        end

        if not okLoop then
            reason = "Loop error"
            warn("[ChliseHub]", err)
        end

        setStatus("OFF | " .. reason)
        _CHLHelpers.resetToggle()
    end)
end

toggleControl = PlaceBox:Toggle({
    Title = "Auto Place",
    Desc = "Pasang/replant pada grid terpilih",
    Value = false,

    Callback = function(on)
        if changingToggle then return end

        if on then
            _CHLHelpers.startAuto()
        else
            _CHLHelpers.stopAuto()
            setStatus("OFF")
        end
    end
})

PlaceBox:Slider({
    Title = "Speed Place (ms)",
    Desc = "Jeda minimum antar placement; skip tile yang masih ada drop (default 140ms)",

    Value = {
        Min = 140,
        Max = 400,
        Default = placeMs
    },

    Step = 10,

    Callback = function(value)
        local n = tonumber(value)

        if n then
            placeMs = math.clamp(
                math.floor(n),
                140,
                400
            )
            config.PNB.placeMs=placeMs

            print(
                "[ChliseHub] Speed:",
                placeMs .. "ms"
            )
        end
    end
})


--==================================================
-- CHLISEHUB V57 - PLAYER-RELATIVE AUTO COLLECT
-- Auto Collect: 5x5 player-relative priority grid, slider radius 1..6, native cap 2.
-- Native takeDrop request; no direct ByteNet, no spoofing.
--==================================================

-- V67 DELTA FIX: isolate 40 collect locals from the main chunk
-- The UI callbacks retain these variables through closures.
do

local collectToken = 0
local collectTiles = 2 -- 5x5 player-relative grid, same footprint as Place/Break
local collectRadius = math.clamp(math.floor(tonumber(config.PNB.collectRadius) or 2),1,6) -- saved config
local collectNativeCap = 2 -- observed working radius, never fabricate pickup above this
-- PNB collector check cadence (milliseconds); adjustable in its own UI.
-- Default stays 250ms for existing users, and the selection/last priority
-- rules and native request cooldowns are not modified by this setting.
local collectIntervalMs = math.clamp(math.floor(tonumber(config.PNB.collectIntervalMs) or 250),250,500)
config.PNB.collectIntervalMs=collectIntervalMs
-- V68 ordered priority on a PLAYER-RELATIVE 5x5 grid.
-- Empty priority selection = scan all 25 tiles; no final-priority bypass.
 function _CHLHelpers.normalizeCollectGrid(offsets)
    local result,seen={},{}
    for _,o in ipairs(type(offsets)=="table" and offsets or {}) do
        if type(o)=="table" and type(o.dx)=="number" and type(o.dy)=="number"
            and o.dx%1==0 and o.dy%1==0 and math.abs(o.dx)<=2 and math.abs(o.dy)<=2 then
            local key=o.dx..","..o.dy
            if not seen[key] then
                seen[key]=true
                result[#result+1]={dx=o.dx,dy=o.dy}
            end
        end
    end
    return result
end
local collectOrder = _CHLHelpers.normalizeCollectGrid(env.ChliseHubSavedCollectPriority)
-- No explicit priority means no final-tile exemption (safe default).
env.ChliseHubCollectLastPriorityOffset = nil
 function _CHLHelpers.publishFinalCollectPriority()
    local saved = {}
    for _, tile in ipairs(collectOrder) do
        saved[#saved+1] = {dx=tile.dx, dy=tile.dy}
    end
    env.ChliseHubSavedCollectPriority = saved
    local last = collectOrder[#collectOrder]
    if last then
        env.ChliseHubCollectLastPriorityOffset = {dx=last.dx, dy=last.dy}
        print("[COLLECT LAST PRIORITY]", last.dx, last.dy,
            "| Place allowed with remaining drop only on this tile")
    else
        env.ChliseHubCollectLastPriorityOffset = nil
        print("[COLLECT LAST PRIORITY] None; all tiles keep drop guard")
    end
end
local collectCursor = 1
local collectHoldLogAt = 0 -- rate limit messages for a stubborn tile
local collectLastSkipLogAt = 0
local collectOutOfReachLogAt = 0
local COLLECT_LAST_STOCK_THRESHOLD = 50 -- collect final selected tile only at/below this stock

 function _CHLHelpers.collectOffsetKey(dx, dy)
    return tostring(dx) .. "," .. tostring(dy)
end
 function _CHLHelpers.collectPrioritySlots()
    if #collectOrder > 0 then return collectOrder end
    local defaults = {}
    for dy = -2, 2 do
        for dx = -2, 2 do
            defaults[#defaults+1] = {dx=dx, dy=dy}
        end
    end
    return defaults
end
 function _CHLHelpers.collectTileOffset(drop, state)
    if not state or type(drop.x) ~= "number" or type(drop.y) ~= "number" then return nil end
    local dx = math.floor(drop.x) - math.floor(state.x)
    local dy = math.floor(drop.y) - math.floor(state.y - 0.475)
    if math.abs(dx) > collectTiles or math.abs(dy) > collectTiles then return nil end
    return _CHLHelpers.collectOffsetKey(dx, dy)
end

local collectFilter = {Gems=true, Seed=true, Block=true}
env.ChliseHubSkipCollectGems = false
local collectCooldowns = {}
local collectPending = {}
-- Concurrent requests only for distinct Gems UIDs in the active priority tile.
local gemsBatchInflight = {}
local gemsBatchActive = 0
local GEMS_BATCH_LIMIT = 5
local collectStats = {requests=0, observed=0, unconfirmed=0, gemsObserved=0,
    localApplied=0, localFailed=0,
    category={Gems={requests=0,changed=0,unconfirmed=0},
              Seed={requests=0,changed=0,unconfirmed=0},
              Block={requests=0,changed=0,unconfirmed=0}}}
local consecutiveFailures = 0
-- A UID the server keeps refusing (response 0) HELD the strict priority
-- cursor forever: Auto Collect stopped taking anything else (00:07 log,
-- Gems UID 36-39 refused, loot piling up). After 3 refusals skip it 30 s.
local collectDead = {}
 function _CHLHelpers.collectGhostRestored(drop)
    collectDead[drop.uid]=nil
    collectCooldowns[drop.uid]=nil
end
local collectToggle
local updatingCollectToggle = false

 function _CHLHelpers.stopCollect()
    collectEnabled = false
    collectToken += 1
end

 function _CHLHelpers.resetCollectToggle()
    if collectToggle and not updatingCollectToggle then
        updatingCollectToggle = true
        pcall(function() collectToggle:Set(false) end)
        updatingCollectToggle = false
    end
end

 function _CHLHelpers.categoryOf(drop)
    if type(drop) ~= "table" or type(drop.id) ~= "number" then return nil end
    if drop.id == 112 then return "Gems" end
    local item = db[drop.id]
    if not item then return nil end
    if item.kind == "seed" then return "Seed" end
    return "Block"
end

 function _CHLHelpers.getDrops()
    local fn = rawget(world, "dropList")
    if type(fn) ~= "function" then return nil end
    local ok, drops = pcall(fn)
    if ok and type(drops) == "table" then return drops end
end

 function _CHLHelpers.findDrop(uid)
    local list = _CHLHelpers.getDrops()
    if not list then return nil end
    for _, drop in pairs(list) do
        if _CHLHelpers.isHiddenCollectDrop(drop) then continue end
        if type(drop) == "table" and drop.uid == uid then return drop end
    end
end

 function _CHLHelpers.itemName(id)
    if id == 112 then return "Gems" end
    return db[id] and db[id].name or ("Item " .. tostring(id))
end

 function _CHLHelpers.roomFor(id, requested)
    if id == 112 then return requested end
    local active = _CHLHelpers.getGameInventory()
    if active then
        local ok, room = pcall(function()
            if type(active.room) == "function" then return active:room(id) end
        end)
        if ok and type(room) == "number" then
            return math.max(0, math.floor(room))
        end
    end
    -- ANCH requests up to the drop amount; without verified inventory
    -- room this value is not a capacity guarantee.
    return requested
end

 function _CHLHelpers.onCollectArea(drop)
    local s = _CHLHelpers.getState()
    if not s or type(drop.x) ~= "number" or type(drop.y) ~= "number" then return false end
    local px, py = math.floor(s.x), math.floor(s.y - 0.475)
    if math.abs(math.floor(drop.x) - px) > collectTiles
        or math.abs(math.floor(drop.y) - py) > collectTiles then return false end
    if #collectOrder == 0 then return true end
    local offset = _CHLHelpers.collectOffsetKey(math.floor(drop.x) - px, math.floor(drop.y) - py)
    for _, point in ipairs(collectOrder) do
        if _CHLHelpers.collectOffsetKey(point.dx, point.dy) == offset then return true end
    end
    return false
end

 function _CHLHelpers.nearPlayer(drop)
    local s = _CHLHelpers.getState()
    if not s or type(drop.x) ~= "number" or type(drop.y) ~= "number" then return false end
    local effectiveRadius = math.min(collectRadius, collectNativeCap)
    local dx = drop.x - s.x
    local dy = drop.y - (s.y - 0.475)
    if dx*dx + dy*dy <= effectiveRadius*effectiveRadius then return true end
    -- Dropped items are anchored to world tiles, but their reported positions
    -- may be at the left/top edge rather than the center. Comparing an edge
    -- point against a centered player falsely excludes the first far-side
    -- priority cell (e.g. offset -1,-1) while the opposite edge works.
    -- Test tile-center distance as a fallback; never bypass the 2-tile cap
    -- or the game's own native TakeDrop range/refusal response.
    local px,py=math.floor(s.x),math.floor(s.y-0.475)
    local tx,ty=math.floor(drop.x),math.floor(drop.y)
    local cx,cy=tx-px,ty-py
    return cx*cx+cy*cy <= effectiveRadius*effectiveRadius
end

 function _CHLHelpers.liveCollect(token, generation)
    return collectEnabled and collectToken == token
        and env.ChliseHubCollectGeneration == generation
end

 function _CHLHelpers.getTakeDropRemote()
    local ok, remote = pcall(function()
        local rs = game:GetService("ReplicatedStorage")
        local folder = rs:FindFirstChild("WorldRemotes")
        return folder and folder:FindFirstChild("TakeDrop")
    end)
    if ok and remote and remote:IsA("RemoteFunction") then return remote end
end

-- Locate the optional Gems UI module, as ANCH does via getgc.
local gemUi
local gemUiMissAt = -1000
 function _CHLHelpers.locateGemUi()
        _CHLHelpers.hitchMark("locateGemUi")
    if gemUi and type(rawget(gemUi, "addGems")) == "function" then return gemUi end
    -- v1.0.133: a miss used to re-walk the whole GC on EVERY gem pickup
    -- (freeze while harvesting). Retry at most once a minute.
    if os.clock() - gemUiMissAt < 60 then return nil end
    gemUiMissAt = os.clock()
    if type(getgc) ~= "function" then return nil end
    local ok, objs = pcall(getgc, true)
    if ok and type(objs) == "table" then
        for _, obj in pairs(objs) do
            if type(obj) == "table" and type(rawget(obj, "addGems")) == "function" then
                gemUi = obj
                return obj
            end
        end
    end
end

-- Use the game's own drop-list updater, as k.lua does, whenever available.
-- Only accept a nested function that closes over the EXACT live drop list.
local nativeDropUpdater, nativeDropUpdaterList
 function _CHLHelpers.findNativeDropUpdater(list)
    if nativeDropUpdaterList == list and nativeDropUpdater then return nativeDropUpdater end
    nativeDropUpdater, nativeDropUpdaterList = nil, list
    local dropTaken = rawget(world, "dropTaken")
    if type(dropTaken) ~= "function" or type(list) ~= "table" then return nil end
    for _, candidate in ipairs(_CHLHelpers.getUpvaluesSafe(dropTaken)) do
        if type(candidate) == "function" then
            for _, uv in ipairs(_CHLHelpers.getUpvaluesSafe(candidate)) do
                if rawequal(uv, list) then
                    nativeDropUpdater = candidate
                    return candidate
                end
            end
        end
    end
    return nil
end

 function _CHLHelpers.refreshDropCountLabel(entry, remaining)
    if remaining <= 0 then return end
    pcall(function()
        if type(entry.setGem) == "function" then
            entry.setGem(remaining)
        elseif entry.count and type(entry.count.set) == "function" then
            entry.count:set(remaining > 1 and tostring(remaining) or "")
        end
    end)
end

-- Matches ANCH's optimistic client reconciliation. This changes the
-- local drop list and/or inventory presentation; it is NOT a server receipt.
 function _CHLHelpers.reconcileLocal(drop, amount, initialDropCount, initialInventoryCount)
    local localInvOk = false
    if drop.id == 112 then
        local gems = _CHLHelpers.locateGemUi()
        if gems then
            localInvOk = pcall(gems.addGems, amount)
        end
    else
        local active, source = _CHLHelpers.getGameInventory()
        if not active then active, source = _CHLHelpers.getGameInventory(true) end
        if active and type(active.add) == "function" then
            local before
            if type(active.count) == "function" then
                pcall(function() before = active:count(drop.id) end)
            end
            -- The game callback may already have credited some/all of the item.
            -- Only reconcile the still-missing delta, never add the award twice.
            local toAdd = amount
            if type(initialInventoryCount) == "number" and type(before) == "number" then
                toAdd = math.max(0, amount - math.max(0, before - initialInventoryCount))
            end
            if toAdd > 0 then
                localInvOk = pcall(function() active:add(drop.id, toAdd) end)
            else
                localInvOk = true
            end
            -- Inventory:add() applies ANCH-style optimistic LOCAL state;
            -- notify UI listeners after a successful local operation.
            if localInvOk then
                local after
                if type(active.count) == "function" then
                    pcall(function() after = active:count(drop.id) end)
                end
                local notified = _CHLHelpers.refreshInventoryGui(active)
                print("[INV V51]", _CHLHelpers.itemName(drop.id),
                    "source", source, "count", tostring(before), "->",
                    tostring(after), "refresh", notified, "LOCAL ONLY / RELOG TO VERIFY")
            end
        else
            warn("[INV V51] No live inventory supporting add(); client add skipped")
        end
    end

    local list = _CHLHelpers.getDrops()
    local updated = false
    if list then
        for i, entry in pairs(list) do
            if entry == drop then
                -- If World.dropTaken already touched n, trust its latest state:
                -- subtracting again would make a partially taken stack vanish.
                local liveCount = tonumber(entry.n) or 0
                local rest
                if type(initialDropCount) == "number" and liveCount ~= initialDropCount then
                    rest = math.max(0, liveCount)
                else
                    rest = math.max(0, (initialDropCount or liveCount) - amount)
                end
                -- Update through the native callback when the game has not
                -- already changed the drop. That callback also updates the
                -- visible stack-count label; assigning entry.n alone does not.
                local nativeApplied = false
                if liveCount == initialDropCount then
                    local nativeUpdate = _CHLHelpers.findNativeDropUpdater(list)
                    if nativeUpdate then
                        nativeApplied = pcall(nativeUpdate, entry, rest)
                    end
                end
                if not nativeApplied then
                    if rest > 0 then
                        entry.n = rest
                        _CHLHelpers.refreshDropCountLabel(entry, rest)
                    else
                        -- The server/game callback may have removed the entry
                        -- while takeDrop was pending. Do not remove twice.
                        if type(i) == "number" then
                            table.remove(list, i)
                        else
                            list[i] = nil
                        end
                        if typeof(entry.frame) == "Instance" then
                            pcall(function() entry.frame:Destroy() end)
                        end
                    end
                else
                    -- Native callback may leave the label stale on some clients.
                    _CHLHelpers.refreshDropCountLabel(entry, rest)
                end
                if rest > 0 then
                    entry.flown = nil
                    if typeof(entry.frame) == "Instance" then
                        pcall(function() entry.frame.Visible = not entry.culled end)
                    end
                end
                print("[COLLECT DROP REMAINING]", "UID", tostring(entry.uid),
                    "before", tostring(initialDropCount),
                    "taken", tostring(amount),
                    "remaining", tostring(rest), "nativeUI", nativeApplied)
                updated = true
                break
            end
        end
    end
    return localInvOk, updated
end

 function _CHLHelpers.collectPickupReady(drop)
    if type(drop) ~= "table" or type(drop.x) ~= "number" or type(drop.y) ~= "number" then
        return false, "invalid drop"
    end
    local take = rawget(world, "takeDrop")
    local cached = _CHLHelpers.collectPickupContext
    if not cached or cached.take ~= take then
        cached = {take=take}
        for _, candidate in pairs(_CHLHelpers.getUpvaluesSafe(take)) do
            if type(candidate) == "table" and rawget(candidate,"world") == world
                and type(rawget(candidate,"solidAt")) == "function" then
                cached.native = candidate
                break
            end
        end
        _CHLHelpers.collectPickupContext = cached
    end
    local native = cached.native
    if native then
        if native.dead or world.ghost then return false, "player unavailable" end
        if type(world.combinerShut) == "function" then
            local ok, shut = pcall(world.combinerShut, math.floor(drop.x), math.floor(drop.y))
            if not ok or shut then return false, "closed combiner" end
        end
        local okSolid, solid = pcall(native.solidAt, math.floor(drop.x), math.floor(drop.y))
        if not okSolid or solid then return false, "blocked drop" end
    else
        -- No GC scan; keep the configured two-tile range in nearPlayer/collectOne.
        local state = _CHLHelpers.getState()
        if not state or state.dead or world.ghost then return false, "player unavailable" end
        local row = world.fg and world.fg[math.floor(drop.y)]
        local id = row and row[math.floor(drop.x)]
        local item = id and db[id]
        if item and item.solid then return false, "blocked drop" end
    end
    if os.clock() < (tonumber(drop.readyAt) or 0) then return false, "not ready" end
    return true
end

 function _CHLHelpers.collectOne(drop, token, generation)
    if dropPause or guardPaused or not _CHLHelpers.liveCollect(token, generation) then return end
    if os.clock() < (env.ChliseHubNoCollectUntil or 0) then return end
    if type(drop) ~= "table" or type(drop.uid) ~= "number"
        or type(drop.id) ~= "number" or type(drop.n) ~= "number"
        or drop.n <= 0 then return end
    local category = _CHLHelpers.categoryOf(drop)
    if not category or collectFilter[category] ~= true
        or drop.taking or drop.pending or drop.display
        or (drop.armed == false and drop.id ~= 112)
        or not _CHLHelpers.onCollectArea(drop) or not _CHLHelpers.nearPlayer(drop) then return end

    local uid, id = drop.uid, drop.id
    if collectPending[uid] or os.clock() < (collectCooldowns[uid] or 0) then return end
    local takeDrop = rawget(world, "takeDrop")
    local remote = _CHLHelpers.getTakeDropRemote()
    if type(takeDrop) ~= "function" and not remote then
        warn("[COLLECT] No native takeDrop or TakeDrop remote")
        _CHLHelpers.stopCollect(); _CHLHelpers.resetCollectToggle(); return
    end
    local current = _CHLHelpers.findDrop(uid)
    if not current or current.id ~= id or type(current.n) ~= "number"
        or current.n <= 0 or current.taking or current.pending
        or current.display or not _CHLHelpers.onCollectArea(current)
        or not _CHLHelpers.nearPlayer(current) then return end

    if dropPause or guardPaused then return end
    -- Recheck native eligibility immediately before reserving the UID.
    if not _CHLHelpers.collectPickupReady(current) then return end
    -- ANCH behavior: request the whole drop (capped by inventory room).
    local amount = math.min(math.floor(current.n), _CHLHelpers.roomFor(id, math.floor(current.n)))
    if amount <= 0 then
        collectCooldowns[uid] = os.clock() + 1
        return
    end
    local s = _CHLHelpers.getState()
    if not s then return end
    local dx, dy = current.x - s.x, current.y - (s.y - 0.475)
    local dist = math.sqrt(dx * dx + dy * dy)
    if dist > math.min(collectRadius, collectNativeCap) then return end

    -- Snapshot before yielding to World.takeDrop / InvokeServer.
    local initialDropCount = math.floor(current.n)
    local initialInventoryCount
    if id ~= 112 then
        local active = _CHLHelpers.getGameInventory()
        if active and type(active.count) == "function" then
            pcall(function() initialInventoryCount = active:count(id) end)
        end
    end

    local counter = collectStats.category[category]
    collectPending[uid] = true
    current.taking = true -- ANCH hides drop while the request is pending
    if typeof(current.frame) == "Instance" then
        pcall(function() current.frame.Visible = false end)
    end
    collectStats.requests += 1
    counter.requests += 1
    print("[COLLECT REQUEST ANCH]", category, _CHLHelpers.itemName(id), "UID", uid,
        "want", amount, "distance", math.floor(dist*1000)/1000)

    local ok, response
    if type(takeDrop) == "function" then
        ok, response = pcall(takeDrop, uid, amount)
    else
        ok, response = pcall(function() return remote:InvokeServer(uid, amount) end)
    end
    current.taking = false

    if not _CHLHelpers.liveCollect(token, generation) then
        if typeof(current.frame) == "Instance" then
            pcall(function() current.frame.Visible = not current.culled end)
        end
        collectPending[uid] = nil
        return
    end
    if not ok or type(response) ~= "number" or response <= 0 then
        collectStats.unconfirmed += 1
        counter.unconfirmed += 1
        consecutiveFailures += 1
        current.refused = os.clock()
        current.failN = (current.failN or 0) + 1
        current.chliseZeroRefusals = (ok and response == 0)
            and ((current.chliseZeroRefusals or 0) + 1) or 0
        collectCooldowns[uid] = os.clock() + math.min(8, current.failN)
        if current.failN >= 3 then
            collectDead[uid] = os.clock() + 30
            if (current.chliseZeroRefusals or 0) < 3 then
                print("[COLLECT SKIP] UID", uid, _CHLHelpers.itemName(id), "unconfirmed", current.failN, "x -> skip 30s")
            end
        end
        current.flown = nil
        if (current.chliseZeroRefusals or 0) >= 3 then
            _CHLHelpers.hideRejectedCollectDrop(current)
        elseif typeof(current.frame) == "Instance" then
            pcall(function() current.frame.Visible = not current.culled end)
        end
        warn("[COLLECT REFUSED]", category, _CHLHelpers.itemName(id), "UID", uid,
            "ok", ok, "response", tostring(response))
    else
        -- Follow ANCH: treat a numeric positive response as awarded quantity
        -- for *local presentation*. We explicitly do not call it server verified.
        local awarded = math.max(0, math.floor(math.min(response, amount, initialDropCount)))
        local invApplied, dropApplied = _CHLHelpers.reconcileLocal(current, awarded, initialDropCount, initialInventoryCount)
        collectStats.localApplied += 1
        counter.changed += dropApplied and 1 or 0
        if dropApplied then collectStats.observed += 1 end
        if id == 112 and dropApplied then collectStats.gemsObserved += 1 end
        if not dropApplied then collectStats.localFailed += 1 end
        consecutiveFailures = 0
        current.failN = 0
        current.chliseZeroRefusals = 0
        current.refused = nil
        collectDead[uid] = nil
        collectCooldowns[uid] = os.clock() + 0.3
        print("[COLLECT LOCAL APPLIED / SERVER UNVERIFIED]", category,
            _CHLHelpers.itemName(id), "UID", uid, "response", response,
            "localInventoryUpdated", invApplied,
            "localDropUpdated", dropApplied)
    end
    collectPending[uid] = nil
    -- V57: failures must NOT advance to the next priority slot.
    -- Existing per-UID cooldown grows to 8s, so repeating a rejected pickup
    -- does not spam requests. Manual OFF always cancels the loop.
    if consecutiveFailures >= 3 and _CHLHelpers.liveCollect(token, generation)
        and not _CHLHelpers.isHiddenCollectDrop(current) then
        if os.clock() - collectHoldLogAt >= 2 then
            collectHoldLogAt = os.clock()
            warn("[COLLECT PRIORITY HOLD] Repeated request refusals; keep current tile, retry after UID cooldown")
        end
    end
end

do
 local make=(function()
return function(d)
 local env,world=d.env,d.world
 local function contents(x,y,id)
  local ok,list=pcall(world.displays.get,x,y)
  if not ok then return nil,'Data Display Box sedang tidak tersedia'end
  if list==nil then return 0 end
  if type(list)~='table'then return nil,'Isi Display Box belum siap'end
  local total=0
  for _,slot in pairs(list)do
   if type(slot)~='table'or type(slot[1])~='number'or type(slot[2])~='number'or slot[2]<0 or slot[2]%1~=0 then return nil,'Data Display Box tidak valid'end
   if slot[2]>0 and slot[1]~=id then return nil,'STOCK Display Box harus khusus material Place pilihan'end
   if slot[1]==id then total+=slot[2]end
  end
  return total
 end
 local function inventory(c,id)
  local ok,n=pcall(d.serverCount,c,id)
  if not ok or type(n)~='number'or n<0 or n>200 or n%1~=0 then return nil end
  local old=c.inv:count(id)
  if old<n then c.inv:add(id,n-old)elseif old>n then c.inv:remove(id,old-n)end
  if old~=n and d.refresh then d.refresh(c.inv)end
  return n
 end
 local function finish(f,c,live)
  local deadline=d.now()+4
  repeat
   if not live()or world.fg~=f.fg or d.worldKey()~=f.world then return false,'Konfirmasi STOCK terputus; tidak mengirim ulang'end
   local stored,why=contents(f.x,f.y,f.id)
   if stored==nil then return false,why end
   local bag=inventory(c,f.id)
   -- Place may spend material while the acknowledged withdrawal is arriving.
   if bag and stored==f.box-f.amount then
    env.ChliseHubPNBDisplayFlight=nil
    if bag>=200 or stored==0 then env.ChliseHubPNBRestockTarget=nil end
    if bag>=200 then return true,'STOCK 200/200 | PNB tetap berjalan'end
    if stored==0 then return true,'Display Box STOCK habis | Tas '..bag..'/200'end
    return true,'Restock '..bag..'/200 | PNB tetap berjalan'
   end
   d.wait(.15)
  until d.now()>=deadline
  return false,'Konfirmasi STOCK tertunda; PNB tetap berjalan, tidak mengirim ulang'
 end
 return function(x,y,id,live)
  if not live()then return false,'Collect dihentikan'end
  local c=d.context()
  if not c or c.world~=world or not c.inv or type(world.call)~='function'or type(world.backpackNow)~='function'
   or not world.displays or type(world.displays.get)~='function'then return false,'Native Display Box belum siap'end
  local origin,fg=d.worldKey(),world.fg
  local function active()return live()and d.worldKey()==origin and world.fg==fg end
  if not d.allowed(id)then return false,'Material Place tidak termasuk filter Collect'end
  if not world.fg[y]or world.fg[y][x]~=1422 then return false,'Tile STOCK bukan Display Box'end
  local f=env.ChliseHubPNBDisplayFlight
  if f then
   if f.world~=origin or f.fg~=fg or f.x~=x or f.y~=y or f.id~=id then return false,'Periksa transaksi STOCK sebelumnya sebelum mengganti world/tile/item'end
   if not f.accepted then return false,'Transaksi STOCK belum pasti; tidak mengirim ulang'end
   return finish(f,c,active)
  end
  if math.abs(c.px-(x+.5))>1.8 or math.abs(c.py-.475-(y+.5))>1.8 then return false,'Display Box STOCK di luar jangkauan'end
  local before=inventory(c,id)
  if not before then return false,'Stok server belum terbaca'end
  local target=env.ChliseHubPNBRestockTarget
  local started=target and target.world==origin and target.fg==fg and target.x==x and target.y==y and target.id==id
  if not started and before>50 then return false,'STOCK menunggu material Place 50 atau kurang'end
  env.ChliseHubPNBRestockTarget={world=origin,fg=fg,x=x,y=y,id=id}
  if before>=200 then env.ChliseHubPNBRestockTarget=nil;return true,'STOCK 200/200 | PNB tetap berjalan'end
  local box,why=contents(x,y,id)
  if box==nil then return false,why end
  if box==0 then env.ChliseHubPNBRestockTarget=nil;return true,'Display Box STOCK habis'end
  if not active()then return false,'Collect dihentikan'end
  f={x=x,y=y,id=id,world=origin,fg=fg,before=before,box=box}
  env.ChliseHubPNBDisplayFlight=f
  local called,accepted,reply=pcall(world.call,'DisplayItem',x,y,nil,world.backpackNow(),c.worn)
  if not called then return false,'Koneksi STOCK terputus; tidak mengirim ulang'end
  if accepted~=true then env.ChliseHubPNBDisplayFlight=nil;return false,tostring(reply or 'Server menolak pengambilan STOCK')end
  if type(reply)~='table'or type(reply.taken)~='table'then return false,'Receipt STOCK tidak lengkap; tidak mengirim ulang'end
  local amount=0
  for _,slot in pairs(reply.taken)do
   if type(slot)~='table'or slot[1]~=id or type(slot[2])~='number'or slot[2]<0 or slot[2]%1~=0 then return false,'Isi STOCK berubah; periksa item terambil'end
   amount+=slot[2]
  end
  if amount<=0 then env.ChliseHubPNBDisplayFlight=nil;return false,'Belum ada material STOCK terambil'end
  -- Concurrent Place can create more room after the pre-request inventory read.
  if amount>math.min(200,box)then return false,'Jumlah receipt STOCK tidak sesuai'end
  f.accepted=true;f.amount=amount
  return finish(f,c,active)
 end
end

 end)()
 _CHLHelpers.pnbDisplayStock=make({env=env,world=world,worldKey=refs.worldKey,
  context=function()return env.ChliseHubDirectPhysics end,
  allowed=function(id)return id==selectedId and collectFilter[_CHLHelpers.categoryOf({id=id})]==true end,
  serverCount=function(c,id)
   local data=require(c.Shared.Net).call('GetInventory')
   assert(type(data)=='table'and type(data.slots)=='table','Inventory server belum siap')
   local n=0
   for _,slot in pairs(data.slots)do
    assert(type(slot)=='table','Slot inventory server tidak valid')
    if (slot.id or slot[1])==id then
     local amount=slot.n or slot[2]
     assert(type(amount)=='number'and amount>=0 and amount%1==0,'Stok server tidak valid')
     n+=amount
    end
   end
   return n
  end,refresh=function(target)_CHLHelpers.refreshInventoryGui(target,true)end,report=function(text)_CHLHelpers.collectStatus(text)end,now=os.clock,wait=task.wait})
end

 function _CHLHelpers.startCollect()
    if collectEnabled then return end
    if (type(rawget(world, "takeDrop")) ~= "function" and not _CHLHelpers.getTakeDropRemote())
        or type(rawget(world, "dropList")) ~= "function" then
        warn("[COLLECT] World functions unavailable")
        _CHLHelpers.resetCollectToggle()
        return
    end

    collectEnabled = true
    collectCursor = 1
    consecutiveFailures = 0
    collectToken += 1
    local token = collectToken
    local generation = env.ChliseHubCollectGeneration
    print("[COLLECT] ON | ANCH-style remote | area:", (2 * collectTiles + 1) .. "x" .. (2 * collectTiles + 1), "| tiles:", collectTiles, "| physical radius:", collectRadius)

    task.spawn(function()
        local ok, err = pcall(function()
            while _CHLHelpers.liveCollect(token, generation) do
                if dropPause or guardPaused then
                    task.wait(0.07)
                    continue
                end
                local drops = _CHLHelpers.getDrops()
                if drops then
                    -- V57 STRICT PRIORITY: process one selected TILE until
                    -- there are no remaining eligible drops in reach.
                    -- A rejected/pending/cooling-down drop HOLDS the cursor.
                    -- Never move to another tile because a request merely returned.
                    local slots = _CHLHelpers.collectPrioritySlots()
                    local state = _CHLHelpers.getState()
                    if state and #slots > 0 then
                        local idx = ((collectCursor - 1) % #slots) + 1
                        -- The LAST explicitly selected priority is a reserve pickup tile.
                        -- While selected Place block stock is above 50, skip it immediately.
                        -- This must NEVER stall Auto Collect or the independent Place/Break loop.
                        if #collectOrder > 0 and idx == #slots then
                            local stock = nil
                            if type(selectedId) == "number" then
                                local active = _CHLHelpers.getGameInventory()
                                if active then
                                    if type(active.count) == "function" then
                                        local okCount, observed = pcall(function()
                                            return active:count(selectedId)
                                        end)
                                        if okCount and type(observed) == "number" then
                                            stock = observed
                                        end
                                    end
                                    if stock == nil then
                                        stock = _CHLHelpers.slotItemCount(active.slots, selectedId)
                                    end
                                end
                            end
                            -- Unknown stock must NEVER trigger last-priority collect.
                            -- Only explicit, readable stock <= 50 permits collection.
                            local restock=env.ChliseHubPNBDisplayFlight or env.ChliseHubPNBRestockTarget
                            local last=slots[idx]
                            local resuming=restock and restock.world==refs.worldKey() and restock.fg==world.fg
                                and restock.id==selectedId and restock.x==math.floor(state.x)+last.dx
                                and restock.y==math.floor(state.y-.475)+last.dy
                                and _CHLHelpers.tileAt('fg',restock.x,restock.y)==1422
                            if not resuming and (stock == nil or stock > COLLECT_LAST_STOCK_THRESHOLD) then
                                collectCursor = 1
                                local nowSkip = os.clock()
                                if nowSkip - collectLastSkipLogAt >= 3 then
                                    collectLastSkipLogAt = nowSkip
                                    print("[COLLECT LAST SKIP]", "slot", idx, "/", #slots,
                                        "item", selectedId, "stock", stock or "unavailable",
                                        "| only collect when stock <= 50")
                                end
                                task.wait(0.1)
                                continue
                            end
                        end
                        local tile = slots[idx]
                        local tx = math.floor(state.x) + tile.dx
                        local ty = math.floor(state.y - 0.475) + tile.dy
                        if #collectOrder>0 and idx==#slots and type(selectedId)=='number'
                            and _CHLHelpers.tileAt('fg',tx,ty)==1422 then
                            local reserved=env.ChliseHubReservedDropTiles
                            if not (type(reserved)=='table'and reserved[tx..','..ty])then
                                -- Each stock visit yields back to normal Collect/Place/Break.
                                local called,done,why=pcall(_CHLHelpers.pnbDisplayStock,tx,ty,selectedId,function()
                                    if guardPaused or not _CHLHelpers.liveCollect(token,generation)then return false end
                                    local current=_CHLHelpers.getState()
                                    local currentSlots=_CHLHelpers.collectPrioritySlots()
                                    local last=#collectOrder>0 and currentSlots[#currentSlots]
                                    return current and last and math.floor(current.x)+last.dx==tx
                                        and math.floor(current.y-.475)+last.dy==ty
                                end)
                                _CHLHelpers.collectStatus(called and tostring(why or (done and 'STOCK Display Box terambil'or 'STOCK menunggu'))or ('STOCK Display Box: '..tostring(done)))
                            end
                            collectCursor=1
                            task.wait(math.max(.25,collectIntervalMs/1000))
                            continue
                        end
                        local best, bestDistance, blockingUid
                        local gemBatch, gemSeen = {}, {}
                        local now = os.clock()
                        local unreachableCount=0

                        for _, drop in pairs(drops) do
        if _CHLHelpers.isHiddenCollectDrop(drop) then continue end
                            if type(drop) == "table"
                                and type(drop.x) == "number" and type(drop.y) == "number"
                                and type(drop.uid) == "number"
                                and math.floor(drop.x) == tx
                                and math.floor(drop.y) == ty
                                and not (type(env.ChliseHubReservedDropTiles) == "table"
                                    and env.ChliseHubReservedDropTiles[tx .. "," .. ty])
                                and collectFilter[_CHLHelpers.categoryOf(drop)] == true
                                and type(drop.n) == "number" and drop.n > 0
                                and (drop.armed ~= false or drop.id == 112)
                                and os.clock() >= (collectDead[drop.uid] or 0) then
                                if not _CHLHelpers.nearPlayer(drop) then
                                    unreachableCount+=1
                                    continue
                                end

                                local pickupReady, pickupReason = _CHLHelpers.collectPickupReady(drop)
                                if not pickupReady then
                                    if pickupReason == "not ready" then
                                        blockingUid = blockingUid or drop.uid
                                    else
                                        unreachableCount += 1
                                    end
                                    continue
                                end

                                -- Do not hold the priority cursor for an item
                                -- whose inventory stack is full. Leave its remaining
                                -- drop in the world and process other collectible items.
                                local hasRoom = drop.id == 112
                                    or _CHLHelpers.roomFor(drop.id, math.floor(drop.n)) > 0
                                if hasRoom then
                                    if not blockingUid then blockingUid = drop.uid end
                                    if not drop.taking and not drop.pending and not drop.display
                                        and not collectPending[drop.uid]
                                        and not gemsBatchInflight[drop.uid]
                                        and now >= (collectCooldowns[drop.uid] or 0) then
                                        if drop.id == 112 then
                                        if not gemSeen[drop.uid]
                                            and #gemBatch < math.max(0, GEMS_BATCH_LIMIT - gemsBatchActive) then
                                            gemSeen[drop.uid] = true
                                            gemBatch[#gemBatch + 1] = drop
                                        end
                                    else
                                        local dx = drop.x - state.x
                                        local dy = drop.y - (state.y - 0.475)
                                        local distance2 = dx * dx + dy * dy
                                        if not bestDistance or distance2 < bestDistance then
                                            best, bestDistance = drop, distance2
                                        end
                                    end
                                end
                                end -- hasRoom: full stacks never block collect priority
                            end
                        end

                        if #gemBatch > 0 then
                            print("[COLLECT GEMS BATCH]", "slot", idx, "/", #slots,
                                "tile", tx, ty, "concurrent", #gemBatch)
                            for _, gem in ipairs(gemBatch) do
                                -- Reserve UID before spawning; never schedule it twice.
                                local uid = gem.uid
                                gemsBatchInflight[uid] = true
                                gemsBatchActive += 1
                                task.spawn(function()
                                    local okBatch, errBatch = pcall(_CHLHelpers.collectOne, gem, token, generation)
                                    gemsBatchInflight[uid] = nil
                                    gemsBatchActive = math.max(0, gemsBatchActive - 1)
                                    if not okBatch then
                                        collectCooldowns[uid] = os.clock() + 2
                                        warn("[COLLECT GEMS BATCH ERROR]", uid, errBatch)
                                    end
                                end)
                            end
                            -- Never advance priority before these UID pickups settle.
                        elseif best then
                            print("[COLLECT PRIORITY TRY]", "slot", idx, "/", #slots,
                                "tile", tx, ty, "UID", best.uid)
                            _CHLHelpers.collectOne(best, token, generation)
                            -- Do not advance here. On the next tick, re-read
                            -- native dropList: advance ONLY when tile is empty.
                        elseif blockingUid then
                            if now - collectHoldLogAt >= 2 then
                                collectHoldLogAt = now
                                print("[COLLECT PRIORITY WAIT]", "slot", idx,
                                    "tile", tx, ty, "UID", blockingUid,
                                    "pending/cooldown/readyAt; not advancing")
                            end
                        else
                            -- If a tile cannot be reached at this standing
                            -- position, report it and revisit on the next
                            -- priority cycle. Never mark it as collected.
                            if unreachableCount>0 and now-collectOutOfReachLogAt>=3 then
                                collectOutOfReachLogAt=now
                                print("[COLLECT PRIORITY DEFERRED] slot",idx,
                                    "tile",tx,ty,"drops",unreachableCount,
                                    "| waiting for ready drop / open tile")
                            end
                            collectCursor = (idx % #slots) + 1
                            if #slots > 1 and now - collectHoldLogAt >= 2 then
                                collectHoldLogAt = now
                                print("[COLLECT PRIORITY NEXT]", idx, "->", collectCursor,
                                    "tile clear / no reachable drop")
                            end
                        end
                    end
                end
                -- UI-adjustable PNB scan cadence. Native pickup and per-UID
                -- cooldowns remain intact; no changes to priority-last logic.
                task.wait(collectIntervalMs / 1000)
            end
        end)
        if not ok then warn("[COLLECT LOOP ERROR]", err) end
        if collectToken == token then
            collectEnabled = false
            _CHLHelpers.resetCollectToggle()
        end
        print("[COLLECT] OFF")
    end)
end

-- V53: one PNB sidebar tab, two independent sections.
-- Auto Collect follows the player and never uses placement grid.
local CollectBox = PlaceTab:Section({
    Title = "Auto Collect",
    Box = true,
    BoxBorder = true,
    Opened = true
})

-- V55 priority popup: select tiles in order 1..9, relative to current player.
local priorityPopup = _CHLHelpers.make("ScreenGui", {
    Name = "ChliseHubCollectPriorityV68_5x5",
    ResetOnSpawn = false, IgnoreGuiInset = true,
    DisplayOrder = 100002, ZIndexBehavior = Enum.ZIndexBehavior.Global,
    Enabled = false
}, uiParent)
env.ChliseHubCollectPriorityUI = priorityPopup

local priorityFrame = _CHLHelpers.make("Frame", {
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(0.5, 0.5),
    Size = UDim2.fromOffset(312, 392),
    BackgroundColor3 = CHLISE_UI.Panel,
    BorderSizePixel = 0, Active = true, Draggable = true, ZIndex = 100
}, priorityPopup)
_CHLHelpers.make("UICorner", { CornerRadius = UDim.new(0, 12) }, priorityFrame)
_CHLHelpers.make("UIStroke", { Color = CHLISE_UI.Outline, Thickness = 1 }, priorityFrame)
_CHLHelpers.responsiveGridPopup(priorityPopup,priorityFrame,312,392)
_CHLHelpers.make("TextLabel", {
    Position = UDim2.fromOffset(12, 9), Size = UDim2.fromOffset(288, 28),
    BackgroundTransparency = 1, Text = "AUTO COLLECT | PRIORITY 5x5",
    TextColor3 = CHLISE_UI.Text, Font = Enum.Font.GothamBold,
    TextSize = 15, ZIndex = 101
}, priorityFrame)
_CHLHelpers.make("TextLabel", {
    Position = UDim2.fromOffset(12, 38), Size = UDim2.fromOffset(288, 35),
    BackgroundTransparency = 1, TextWrapped = true,
    Text = "Tap tile berurutan. Tile terakhir = STOCK. Tap lagi untuk hapus. P = pemain.",
    TextColor3 = CHLISE_UI.Text, Font = Enum.Font.GothamBold,
    TextSize = 12, ZIndex = 101
}, priorityFrame)
local priorityGrid = _CHLHelpers.make("Frame", {
    Position = UDim2.fromOffset(39, 75), Size = UDim2.fromOffset(235, 235),
    BackgroundTransparency = 1, ZIndex = 101
}, priorityFrame)
_CHLHelpers.make("UIGridLayout", {
    CellSize = UDim2.fromOffset(43, 43), CellPadding = UDim2.fromOffset(5,5),
    SortOrder = Enum.SortOrder.LayoutOrder
}, priorityGrid)
local priorityButtons = {}
 function _CHLHelpers.findPriority(dx, dy)
    for i, tile in ipairs(collectOrder) do
        if tile.dx == dx and tile.dy == dy then return i end
    end
end
 function _CHLHelpers.redrawPriority()
    for _, cell in ipairs(priorityButtons) do
        local i = _CHLHelpers.findPriority(cell.dx, cell.dy)
        if i then
            local stockTile = i == #collectOrder
            cell.button.Text = stockTile and "STOCK"
                or (tostring(i) .. (cell.dx == 0 and cell.dy == 0 and " P" or ""))
            cell.button.TextSize = stockTile and 10 or 13
            cell.button.BackgroundColor3 = CHLISE_UI.GridSelected
        else
            cell.button.Text = cell.dx == 0 and cell.dy == 0 and "P" or "-"
            cell.button.TextSize = 13
            cell.button.BackgroundColor3 = cell.dx == 0 and cell.dy == 0
                and CHLISE_UI.GridCenter or CHLISE_UI.GridIdle
        end
    end
end
for dy = -2, 2 do
    for dx = -2, 2 do
        local b = _CHLHelpers.make("TextButton", {
            LayoutOrder = (dy + 2) * 5 + (dx + 2),
            BackgroundColor3 = CHLISE_UI.GridIdle,
            BorderSizePixel = 0, Text = "-",
            TextSize = 13, TextColor3 = CHLISE_UI.Text, Font = Enum.Font.GothamBold, ZIndex = 102
        }, priorityGrid)
        _CHLHelpers.make("UICorner", { CornerRadius = UDim.new(0, 8) }, b)
        priorityButtons[#priorityButtons+1] = {dx=dx, dy=dy, button=b}
        b.MouseButton1Click:Connect(function()
            local i = _CHLHelpers.findPriority(dx, dy)
            if i then
                table.remove(collectOrder, i)
            else
                collectOrder[#collectOrder+1] = {dx=dx, dy=dy}
            end
            collectCursor = 1
            _CHLHelpers.publishFinalCollectPriority()
            _CHLHelpers.redrawPriority()
            config.save(true)
            print("[COLLECT PRIORITY] Selected tiles:", #collectOrder)
        end)
    end
end
 function _CHLHelpers.priorityButton(label, x, action)
    local b = _CHLHelpers.make("TextButton", {
        Position = UDim2.fromOffset(x, 333), Size = UDim2.fromOffset(134, 34),
        BackgroundColor3 = CHLISE_UI.OrangeDeep, BorderSizePixel = 0,
        Text = label, TextColor3 = CHLISE_UI.Text,
        Font = Enum.Font.GothamBold, TextSize = 12, ZIndex = 103
    }, priorityFrame)
    _CHLHelpers.make("UICorner", { CornerRadius = UDim.new(0,6) }, b)
    b.MouseButton1Click:Connect(action)
end
_CHLHelpers.priorityButton("RESET", 17, function()
    table.clear(collectOrder)
    collectCursor = 1
    _CHLHelpers.publishFinalCollectPriority()
    _CHLHelpers.redrawPriority()
    config.save(true)
    print("[COLLECT PRIORITY] Cleared: all 25 tiles enabled by default")
end)
_CHLHelpers.priorityButton("SELESAI", 162, function()
    priorityPopup.Enabled = false
    _CHLHelpers.publishFinalCollectPriority()
    local saved=config.save(true)
    if not saved then _CHLHelpers.collectStatus("Grid diterapkan; gagal menyimpan config") end
    print("[COLLECT PRIORITY]",saved and "Saved" or "Save failed", #collectOrder, "selected tiles")
    for i, tile in ipairs(collectOrder) do
        print("[PRIORITY TILE]", i, tile.dx, tile.dy)
    end
end)
WindUI:StyleGridPopup(priorityFrame)
_CHLHelpers.publishFinalCollectPriority() -- publish restored order before collect starts
_CHLHelpers.redrawPriority()
CollectBox:Button({
    Title = "Atur Priority Grid 5x5",
    Desc = "Tap tile sesuai urutan 1,2,3... Tile berikutnya hanya setelah tile saat ini kosong.",
    Callback = function()
        _CHLHelpers.redrawPriority()
        priorityPopup.Enabled = true
    end
})
CollectBox:Paragraph({
    Title = "Cara Kerja Priority",
    Desc = "Tile terakhir bertanda STOCK: collect saat stock material <= 50. Tile lain mengikuti urutan. Place menunggu drop habis."
})

collectToggle = CollectBox:Toggle({
    Title = "Auto Collect (Around Player)",
    Desc = "Gems/Seed/Block | Priority Grid 5x5 | Radius 1-6 (native max 2 tiles)",
    Value = false,
    Callback = function(on)
        if updatingCollectToggle then return end
        if on then _CHLHelpers.startCollect() else
            _CHLHelpers.stopCollect()
        end
    end
})

CollectBox:Dropdown({
    Title = "Filter Drop",
    Desc = "Jenis drop di sekitar karakter",
    Values = {"Gems", "Seed", "Block"},
    Value = collectFilterDefault,
    Multi = true,
    AllowNone = true,
    Callback = function(selected)
        local filter = {Gems=false, Seed=false, Block=false}
        if type(selected) == "table" then
            for k, v in pairs(selected) do
                if type(k) == "number" and filter[v] ~= nil then
                    filter[v] = true
                elseif type(k) == "string" and filter[k] ~= nil then
                    filter[k] = v == true
                end
            end
        end
        collectFilter = filter
        env.ChliseHubSkipCollectGems = (filter.Gems == false)
        config.PNB.collectFilter = {Gems=filter.Gems, Seed=filter.Seed, Block=filter.Block}
        if config.AutoSave and config.save then pcall(config.save) end
    end
})

-- V68: slider 1..6 is a UI preference, not a range exploit.
-- The native physical request cap (2) remains enforced until separately verified.
CollectBox:Slider({
    Title = "Radius Auto Collect",
    Desc = "Radius setting 1-6 tiles; pickup request limited to native max 2 tiles",
    Value = {Min=1, Max=6, Default=collectRadius},
    Step = 1,
    Callback = function(value)
        collectRadius = math.clamp(math.floor(tonumber(value) or 2), 1, 6)
        config.PNB.collectRadius=collectRadius
        print("[COLLECT RANGE] slider", collectRadius,
            "| effective request", math.min(collectRadius, collectNativeCap))
    end
})

CollectBox:Slider({
    Title = "Kecepatan Auto Collect",
    Desc = "Jeda pemeriksaan 250-500ms | minimum Free 250ms; priority terakhir tidak diubah",
    Value = {Min=250, Max=500, Default=collectIntervalMs},
    Step = 10,
    Callback = function(value)
        collectIntervalMs = math.clamp(math.floor(tonumber(value) or 250),250,500)
        config.PNB.collectIntervalMs = collectIntervalMs
        print("[COLLECT SPEED]", collectIntervalMs, "ms")
    end
})

-- V68: diagnostic buttons hidden; underlying inventory functions retained.

-- Export Collect through its isolated local scope for Rotation.
env.ChliseHubCollectBridge={
 accepts=function(drop)return collectFilter[_CHLHelpers.categoryOf(drop)]==true and not _CHLHelpers.isHiddenCollectDrop(drop)end,
 snapshotGrid=function()local out={};for _,v in ipairs(collectOrder)do out[#out+1]=table.clone(v)end;return out end,
 applyWorldGrid=function(offsets)
  local normalized=_CHLHelpers.normalizeCollectGrid(offsets)
  if collectEnabled then _CHLHelpers.stopCollect() end
  table.clear(collectOrder)
  for _,o in ipairs(normalized) do
   collectOrder[#collectOrder+1]=o
  end
  collectCursor=1
  _CHLHelpers.publishFinalCollectPriority()
  _CHLHelpers.redrawPriority()
 end,
 start=function() _CHLHelpers.startCollect();return collectEnabled end,
 stop=function() _CHLHelpers.stopCollect() end,
 running=function() return collectEnabled end,
 actionableLoot=function(blockId)
  -- Match the actual pickup filters and world-grid priority, not an
  -- overbroad nearby scan that strands Rotation after PNB is empty.
  local fn=rawget(world,"dropList")
  if type(fn)~="function" then return nil,nil end
  local ok,drops=pcall(fn)
  if not ok or type(drops)~="table" then return nil,nil end
  local state=_CHLHelpers.getState()
  if not state then return nil,nil end
  local actionable,nearby,deferred=0,0,0
  for _,d in pairs(drops) do
        if _CHLHelpers.isHiddenCollectDrop(d) then continue end
   if type(d)=="table" and type(d.id)=="number"
    and type(d.x)=="number" and type(d.y)=="number"
    and (tonumber(d.n) or 0)>0 and not d.display
    and (d.id==blockId or d.id==blockId+1 or d.id==112)
    and not (type(env.ChliseHubReservedDropTiles)=="table"
     and env.ChliseHubReservedDropTiles[math.floor(d.x)..","..math.floor(d.y)])
    and math.abs(d.x-state.x)<=2.6
    and math.abs(d.y-(state.y-0.475))<=2.6 then
    nearby+=1
    local category=_CHLHelpers.categoryOf(d)
    if category and collectFilter[category]==true
     and (d.armed~=false or d.id==112)
     and _CHLHelpers.onCollectArea(d) and _CHLHelpers.nearPlayer(d)
     and (d.id==112 or _CHLHelpers.roomFor(d.id,math.floor(d.n))>0) then
     -- Repeated refusals defer this drop for a later pass.
     -- Ordinary cooldowns and in-flight pickups still hold PNB open.
     local refused=(tonumber(d.failN) or 0)>=3
      and os.clock()<(collectDead[d.uid] or 0)
      and not collectPending[d.uid] and not d.pending and not d.taking
     local ready,reason=_CHLHelpers.collectPickupReady(d)
     local inFlight=collectPending[d.uid] or d.pending or d.taking
     if inFlight or (not refused and (ready or reason=="not ready")) then
      actionable+=1
     else
      deferred+=1
     end
    end
   end
  end
  return actionable,nearby,deferred
 end
}
end -- V67 DELTA FIX: end Auto Collect local scope

--==================================================
-- 11. AUTO BREAK V67: PLAYER-RELATIVE 5x5
-- Keep selected offsets, automatically follow the player's current tile.
-- Native game Punch(x,y,mute,nil); no client tile deletion.
--==================================================

local breakSelected = {}
local savedBreak = env.ChliseHubSavedBreakGrid
if type(savedBreak) == "table" then
    for _, o in ipairs(savedBreak) do
        if type(o) == "table" and type(o.dx) == "number" and type(o.dy) == "number"
            and math.abs(o.dx) <= 2 and math.abs(o.dy) <= 2
            and (o.dx ~= 0 or o.dy ~= 0) then
            breakSelected[tostring(o.dx)..","..tostring(o.dy)] = {dx=o.dx,dy=o.dy}
        end
    end
end
local breakAnchor = nil
local breakAnchorWorld = nil
local breakSpeed = math.clamp(math.floor(tonumber(config.PNB.breakSpeed) or 140),140,1000)
config.PNB.breakSpeed=breakSpeed
local breakAfter = math.clamp(math.floor(tonumber(config.PNB.breakAfter) or 300),300,1000)
config.PNB.breakAfter=breakAfter
local breakMode = config.PNB.breakMode=="Bergantian" and "Bergantian"
    or "Selesaikan per tile"
local breakSwitching = false
local breakToggle
local breakStatus
local breakPunch = nil
local breakCandidateCount = 0
local breakLastDiagnostics = {}
local breakPunchCalls = 0
local breakGridUI
local breakButtons = {}
local breakGeneration = env.ChliseHubBreakGeneration

local breakStatusLast=0
local breakStatusCached=nil
 function _CHLHelpers.breakStatusText(value)
    local now=os.clock()
    if value==breakStatusCached and now-breakStatusLast<3 then return end
    breakStatusCached=value
    breakStatusLast=now
    print("[AUTO BREAK V60]", value)
    env.ChliseHubActivityText("Auto Break",value)
    if breakStatus then
        pcall(function() breakStatus:SetDesc(value) end)
    end
end

 function _CHLHelpers.detectNativePunch()
    -- V60: identify the native `hit` function, not its remoteHit helper.
    -- Observed signature: 4 parameters, newCrack, punchEvent, and the
    -- vending-machine public-area restriction text.
    if type(getConsts) ~= "function" then
        return nil, 0, "debug.getconstants unavailable"
    end
    local found, n = nil, 0
    local objects = gcObjects
    if type(getgc) == "function" then
        local ok, live = pcall(getgc, true)
        if ok and type(live) == "table" then objects = live end
    end
    for _, obj in pairs(objects) do
        if type(obj) == "function" then
            local consts = _CHLHelpers.constantsOf(obj)
            local crack, event, vending = false, false, false
            for _, c in pairs(consts) do
                if c == "newCrack" then crack = true end
                if c == "punchEvent" then event = true end
                if c == "You can't break a Vending Machine in a public area." then
                    vending = true
                end
            end
            if crack and event and vending then
                local params = nil
                pcall(function()
                    local info = debug.getinfo(obj)
                    params = info and info.numparams
                end)
                if params == nil or params == 4 then
                    n += 1
                    found = obj
                end
            end
        end
    end
    if n == 1 then return found, n, nil end
    return nil, n, n == 0 and "Native hit not found" or "Ambiguous native hit candidates"
end

 function _CHLHelpers.breakTileAt(x, y)
    local fg = _CHLHelpers.tileAt("fg", x, y)
    local bg = _CHLHelpers.tileAt("bg", x, y)
    return fg, bg
end

 function _CHLHelpers.breakableId(id)
    -- Match the behavior in k.lua canBreak(): missing DB entries
    -- are not automatically rejected; seeds use the seed hit rule.
    if type(id) ~= "number" or id == 0 then return false end
    local it = db and db[id]
    if type(it) ~= "table" then return true end
    if it.lock or it.area or it.vend or it.display then return false end
    local hits = (it.kind == "seed") and 20 or it.hits
    return hits == nil or tonumber(hits) == nil or tonumber(hits) > 0
end

 function _CHLHelpers.breakLayerAt(x, y)
    local fg, bg = _CHLHelpers.breakTileAt(x, y)
    local bfg=env.ChliseHubBFGRuntime
    if bfg and bfg.active then
        if bfg.valid(bfg.id) and fg==bfg.id then return 'fg',fg end
        return nil,nil
    end
    if _CHLHelpers.breakableId(fg) then return "fg", fg end
    if (fg == 0 or fg == nil) and _CHLHelpers.breakableId(bg) then
        return "bg", bg
    end
    return nil, nil
end

 function _CHLHelpers.breakWithinRange(x, y)
    local state = _CHLHelpers.getState()
    return state and _CHLHelpers.inRange(state, x, y)
end

-- Match Auto Place's integer player-tile anchoring. Rebuild only when the
-- player crosses a tile boundary; the selected 5x5 offsets are preserved.
 function _CHLHelpers.setBreakAnchor()
    local state = _CHLHelpers.getState()
    if not state then return false, false end
    local x, y = math.floor(state.x), math.floor(state.y - 0.475)
    local worldKey = refs.worldKey()
    local moved = not breakAnchor or breakAnchorWorld ~= worldKey
        or breakAnchor.x ~= x or breakAnchor.y ~= y
    if moved then
        breakAnchor = {x = x, y = y}
        breakAnchorWorld = worldKey
        print("[AUTO BREAK GRID FOLLOW PLAYER]", x, y)
        if breakRunning and running then
            _CHLHelpers.setPNBPhase("PLACE", "player moved to another tile")
        end
    end
    return true, moved
end

 function _CHLHelpers.breakList()
    if not _CHLHelpers.setBreakAnchor() then return {} end
    local out = {}
    for _, o in pairs(breakSelected) do
        local x, y = breakAnchor.x + o.dx, breakAnchor.y + o.dy
        if _CHLHelpers.tileAt("fg", x, y) ~= nil then
            table.insert(out, {x = x, y = y})
        end
    end
    table.sort(out, function(a, b)
        return a.y == b.y and a.x < b.x or a.y < b.y
    end)
    return out
end

local breakGui = _CHLHelpers.make("ScreenGui", {
    Name = "ChliseHubBreakGridV59", ResetOnSpawn = false,
    IgnoreGuiInset = true, DisplayOrder = 100001,
    ZIndexBehavior = Enum.ZIndexBehavior.Global, Enabled = false
}, uiParent)
env.ChliseHubBreakGridUI = breakGui
breakGridUI = breakGui

local breakFrame = _CHLHelpers.make("Frame", {
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(0.5, 0.5),
    Size = UDim2.fromOffset(320, 400),
    BackgroundColor3 = CHLISE_UI.Panel,
    BorderSizePixel = 0, Active = true, Draggable = true, ZIndex = 110
}, breakGui)
_CHLHelpers.make("UICorner", {CornerRadius = UDim.new(0, 12)}, breakFrame)
_CHLHelpers.make("UIStroke", {Color = CHLISE_UI.Outline, Thickness = 1}, breakFrame)
_CHLHelpers.responsiveGridPopup(breakGui,breakFrame,320,400)
_CHLHelpers.make("TextLabel", {
    Position = UDim2.fromOffset(15, 12), Size = UDim2.fromOffset(290, 26),
    Text = "CHLISEHUB | AUTO BREAK GRID", BackgroundTransparency = 1,
    TextColor3 = CHLISE_UI.Text, Font = Enum.Font.GothamBold,
    TextSize = 15, ZIndex = 111
}, breakFrame)
_CHLHelpers.make("TextLabel", {
    Position = UDim2.fromOffset(15, 43), Size = UDim2.fromOffset(290, 22),
    Text = "5x5 mengikuti karakter | C = karakter", BackgroundTransparency = 1,
    TextColor3 = CHLISE_UI.Text, Font = Enum.Font.GothamBold,
    TextSize = 12, ZIndex = 111
}, breakFrame)
local breakGridFrame = _CHLHelpers.make("Frame", {
    Position = UDim2.fromOffset(26, 73), Size = UDim2.fromOffset(268, 268),
    BackgroundTransparency = 1, ZIndex = 111
}, breakFrame)
_CHLHelpers.make("UIGridLayout", {
    CellSize = UDim2.fromOffset(50,50),
    CellPadding = UDim2.fromOffset(4,4),
    SortOrder = Enum.SortOrder.LayoutOrder
}, breakGridFrame)

 function _CHLHelpers.breakKey(dx,dy) return tostring(dx)..","..tostring(dy) end
 function _CHLHelpers.breakRefreshGrid()
    for _, cell in ipairs(breakButtons) do
        local chosen = breakSelected[_CHLHelpers.breakKey(cell.dx, cell.dy)]
        if cell.dx == 0 and cell.dy == 0 then
            cell.button.Text = "C"
            cell.button.BackgroundColor3 = CHLISE_UI.GridCenter
        elseif chosen then
            cell.button.Text = "X"
            cell.button.BackgroundColor3 = CHLISE_UI.GridSelected
        else
            cell.button.Text = "-"
            cell.button.BackgroundColor3 = CHLISE_UI.GridIdle
        end
    end
end
for dy = -2,2 do
    for dx = -2,2 do
        local b = _CHLHelpers.make("TextButton", {
            LayoutOrder = (dy+2)*5+dx+3,
            BackgroundColor3 = CHLISE_UI.GridIdle,
            BorderSizePixel = 0, Text = "-",
            TextColor3 = CHLISE_UI.Text, Font = Enum.Font.GothamBold,
            TextSize = 18, ZIndex = 112
        }, breakGridFrame)
        _CHLHelpers.make("UICorner", {CornerRadius = UDim.new(0,6)}, b)
        table.insert(breakButtons, {dx=dx, dy=dy, button=b})
        b.MouseButton1Click:Connect(function()
            if breakRunning or (dx == 0 and dy == 0) then return end
            local k = _CHLHelpers.breakKey(dx,dy)
            if breakSelected[k] then
                breakSelected[k] = nil
            else
                breakSelected[k] = {dx=dx, dy=dy}
            end
            _CHLHelpers.breakRefreshGrid()
        end)
    end
end
 function _CHLHelpers.breakModalButton(title, x, fn)
    local b = _CHLHelpers.make("TextButton", {
        Position = UDim2.fromOffset(x,351), Size = UDim2.fromOffset(135,34),
        BackgroundColor3 = CHLISE_UI.OrangeDeep,
        BorderSizePixel = 0, Text = title,
        TextColor3 = CHLISE_UI.Text,
        Font = Enum.Font.GothamBold, TextSize = 12, ZIndex = 113
    }, breakFrame)
    _CHLHelpers.make("UICorner", {CornerRadius = UDim.new(0,6)}, b)
    b.MouseButton1Click:Connect(fn)
end
_CHLHelpers.breakModalButton("BERSIHKAN", 18, function()
    if breakRunning then return end
    table.clear(breakSelected)
    _CHLHelpers.setBreakAnchor()
    _CHLHelpers.breakRefreshGrid()
end)
_CHLHelpers.breakModalButton("SELESAI", 167, function()
    local tiles = _CHLHelpers.breakList()
    print("[AUTO BREAK GRID] Saved", #tiles, "tiles")
    for _, tile in ipairs(tiles) do
        print("[AUTO BREAK GRID TILE]", tile.x, tile.y)
    end
    local saved = {}
    for _, offset in pairs(breakSelected) do
        saved[#saved+1] = {dx=offset.dx,dy=offset.dy}
    end
    env.ChliseHubSavedBreakGrid = saved
    breakGui.Enabled = false
end)
WindUI:StyleGridPopup(breakFrame)

local BreakBox = PlaceTab:Section({
    Title = "Auto Break",
    Box = true, BoxBorder = true, Opened = true
})

BreakBox:Button({
    Title = "Pilih Grid Break",
    Desc = "Grid 5x5 relatif karakter, otomatis ikut saat pindah tile",
    Callback = function()
        if breakRunning then
            warn("[AUTO BREAK] Matikan Auto Break dulu")
            return
        end
        if not breakAnchor and not _CHLHelpers.setBreakAnchor() then
            warn("[AUTO BREAK] Player unavailable")
            return
        end
        _CHLHelpers.breakRefreshGrid()
        breakGui.Enabled = true
    end
})

BreakBox:Button({
    Title = "Gunakan Grid Place Tersimpan",
    Desc = "Salin offset Place; Break juga mengikuti posisi karakter",
    Callback = function()
        if breakRunning or running then
            warn("[AUTO BREAK GRID] Matikan Place dan Break dahulu")
            return
        end
        local p = env.ChliseHubSavedPlaceGrid
        if type(p) ~= "table" or type(p.anchor) ~= "table"
            or type(p.offsets) ~= "table" then
            warn("[AUTO BREAK GRID] Simpan Grid Place terlebih dahulu")
            return
        end
        table.clear(breakSelected)
        local state = _CHLHelpers.getState()
        if not state then
            warn("[AUTO BREAK GRID] Player unavailable")
            return
        end
        _CHLHelpers.setBreakAnchor()
        for _, o in ipairs(p.offsets) do
            if type(o) == "table" and type(o.dx) == "number"
                and type(o.dy) == "number" then
                breakSelected[_CHLHelpers.breakKey(o.dx,o.dy)] = {dx=o.dx,dy=o.dy}
            end
        end
        _CHLHelpers.breakRefreshGrid()
        local tiles = _CHLHelpers.breakList()
        print("[AUTO BREAK GRID] Copied from Place preset:", #tiles, "tiles")
        for _, tile in ipairs(tiles) do
            print("[AUTO BREAK GRID TILE]", tile.x, tile.y)
        end
    end
})

BreakBox:Dropdown({
    Title = "Mode Break",
    Values = {"Selesaikan per tile", "Bergantian"},
    Value = breakMode,
    Callback = function(v)
        breakMode=tostring(v);config.PNB.breakMode=breakMode
    end
})

-- FG/BG layer selection is automatic: FG first, BG when FG is empty.

BreakBox:Slider({
    Title = "Speed Break (ms)",
    Desc = "Jeda tiap pukulan (default dan minimum 140ms)",
    Value = {Min = 140, Max = 500, Default = breakSpeed},
    Step = 1,
    Callback = function(v)
        breakSpeed = math.clamp(math.floor(tonumber(v) or 140), 140, 1000)
        config.PNB.breakSpeed=breakSpeed
    end
})
BreakBox:Slider({
    Title = "Delay Setelah Hancur (ms)",
    Value = {Min = 300, Max = 1000, Default = breakAfter},
    Step = 50,
    Callback = function(v)
        breakAfter = math.clamp(math.floor(tonumber(v) or 300), 300, 1000)
        config.PNB.breakAfter=breakAfter
    end
})

 function _CHLHelpers.breakAlive(gen)
    return breakRunning and env.ChliseHubBreakGeneration == gen
end

 function _CHLHelpers.breakStop()
    breakRunning = false
    env.ChliseHubBreakGeneration += 1
end

 function _CHLHelpers.breakResetToggle()
    if breakToggle then
        breakSwitching = true
        pcall(function() breakToggle:Set(false) end)
        breakSwitching = false
    end
end

-- Never assume the native call immediately updates local world data.
-- Breaking is counted only after foreground/background actually changes.
 function _CHLHelpers.breakDiagnostic(tile, reason, extra)
    local key = tostring(tile.x)..","..tostring(tile.y)..":"..reason
    local now = os.clock()
    if now - (breakLastDiagnostics[key] or -100) < 2 then return end
    breakLastDiagnostics[key] = now
    local fg, bg = _CHLHelpers.breakTileAt(tile.x, tile.y)
    print("[BREAK SKIP]", tile.x, tile.y, reason,
          "fg", tostring(fg), "bg", tostring(bg),
          "extra", tostring(extra or ""))
end

-- v1.0.147 POTASSIUM: the native punch lazily require()s game modules;
-- Potassium runs our thread at an identity that may not require them
-- ("Cannot require a non-RobloxScript module from a RobloxScript").
-- On that error, retry once at game-script identity (2) and remember.
local punchAsGame = env.ChliseHubPunchAsGame == true
 function _CHLHelpers.callAsGame(fn, ...)
    local setId = setthreadidentity or set_thread_identity or setidentity
        or (syn and syn.set_thread_identity)
    local getId = getthreadidentity or get_thread_identity or getidentity
        or (syn and syn.get_thread_identity)
    if type(setId) ~= "function" then return pcall(fn, ...) end
    local old = type(getId) == "function" and select(2, pcall(getId)) or nil
    pcall(setId, 2)
    local res = table.pack(pcall(fn, ...))
    if type(old) == "number" then pcall(setId, old) end
    return table.unpack(res, 1, res.n)
end

 function _CHLHelpers.punchVisual(fn, x, y)
    if not Anim.fn then _CHLHelpers.findArm() end
    if not _CHLHelpers.swing(x, y) then _CHLHelpers.fallbackActionFX(x, y, "Break") end
    return pcall(fn, x, y, false, nil)
end

 function _CHLHelpers.breakOnce(tile, gen)
    if dropPause or guardPaused then return "paused" end
    local layer, before = _CHLHelpers.breakLayerAt(tile.x,tile.y)
    if not layer then
        _CHLHelpers.breakDiagnostic(tile, "not_breakable")
        return "empty"
    end
    if not _CHLHelpers.breakWithinRange(tile.x,tile.y) then
        _CHLHelpers.breakDiagnostic(tile, "out_of_range")
        return "out_of_range"
    end
    if not breakPunch then return "no_punch" end

    -- k.lua waits 0.32 seconds after placement: early punches may be ignored.
    local placed = env.ChliseHubPlaceAt
    if type(placed) == "table" then
        local at = placed[tostring(tile.x)..","..tostring(tile.y)]
        if type(at) == "number" then
            local remaining = 0.34 - (os.clock() - at)
            if remaining > 0 then task.wait(remaining) end
        end
    end
    if not _CHLHelpers.breakAlive(gen) or dropPause then return "stopped" end
    -- Do not punch a stale world coordinate after the player moves.
    if not _CHLHelpers.setBreakAnchor() or not breakAnchor
        or not breakSelected[tostring(tile.x - breakAnchor.x)
            .. "," .. tostring(tile.y - breakAnchor.y)]
        or not _CHLHelpers.breakWithinRange(tile.x, tile.y) then
        return "moved"
    end

    breakPunchCalls += 1
    local callNumber = breakPunchCalls
    if callNumber <= 20 or callNumber % 10 == 0 then
        print("[BREAK HIT]", callNumber, "tile",tile.x,tile.y,
              "layer",layer,"id",before,"punch",tostring(breakPunch))
    end
    if dropPause or guardPaused then return "paused" end
    -- Try the verified renderer swing first. This game build did not
    -- expose its arm-action upvalue, so fall back to native local FX.
    if not Anim.fn then _CHLHelpers.findArm() end
    local armPlayed=_CHLHelpers.swing(tile.x,tile.y)
    if not armPlayed then _CHLHelpers.fallbackActionFX(tile.x,tile.y,"Break") end
    _CHLHelpers.markPNBBreak(tile.x,tile.y,layer)
    -- Native hit signature is (x,y,mute,extra). With mute=false,
    -- let the game's own hit audio/visual pathway run when supported.
    -- This is still the SINGLE authoritative break call.
    local ok, result
    if punchAsGame then
        ok, result = _CHLHelpers.callAsGame(breakPunch, tile.x, tile.y, false, nil)
    else
        ok, result = pcall(breakPunch, tile.x, tile.y, false, nil)
        if not ok and tostring(result):find("Cannot require", 1, true) then
            ok, result = _CHLHelpers.callAsGame(breakPunch, tile.x, tile.y, false, nil)
            if ok then
                punchAsGame = true
                env.ChliseHubPunchAsGame = true
                print("[AUTO BREAK] punch needs game identity (Potassium) -> enabled")
            end
        end
    end
    if not ok then
        warn("[AUTO BREAK PUNCH ERROR]", result)
        return "error"
    end
    local deadline = os.clock() + math.min(0.26, math.max(0.08, breakSpeed / 1000 - 0.02))
    while _CHLHelpers.breakAlive(gen) and os.clock() < deadline do
        local after = _CHLHelpers.tileAt(layer, tile.x, tile.y)
        if after ~= before then
            print("[BREAK TILE CHANGE]", tile.x,tile.y,layer,
                  tostring(before),"->",tostring(after),
                  "result",tostring(result))
            -- A change to another nonzero ID can also be another script
            -- placing a new block; do not count that as a confirmed break.
            return after == 0 and "broke" or "changed"
        end
        task.wait(0.025)
    end
    if callNumber <= 20 or callNumber % 10 == 0 then
        print("[BREAK NO CHANGE]",callNumber,"tile",tile.x,tile.y,
              "layer",layer,"id",before,"return",tostring(result))
    end
    return "hit"
end

 function _CHLHelpers.startBreak()
    if breakRunning then return end
    local tiles = _CHLHelpers.breakList()
    if #tiles == 0 then
        _CHLHelpers.breakStatusText("Pilih grid Auto Break dahulu")
        _CHLHelpers.breakResetToggle()
        return
    end
    breakPunch, breakCandidateCount = _CHLHelpers.detectNativePunch()
    print("[BREAK PUNCH DETECTION] candidates",breakCandidateCount,
          "selected",breakPunch ~= nil)
    if not breakPunch then
        _CHLHelpers.breakStatusText("Native punch belum ditemukan ("..breakCandidateCount.." kandidat)")
        warn("[AUTO BREAK] Native hit function belum teridentifikasi secara unik")
        _CHLHelpers.breakResetToggle()
        return
    end
    breakRunning = true
    do
        local s=_CHLHelpers.getState()
        local name=type(rawget(world,"name"))=="string" and rawget(world,"name") or ""
        if s and name~="" and not env.ChliseHubDirtProduction then
            env.ChliseHubPNBHome={x=math.floor(s.x),y=math.floor(s.y-0.475),world=name}
            print("[CH RETURN] PNB home saved",name,env.ChliseHubPNBHome.x,env.ChliseHubPNBHome.y)
        end
    end
    if running then _CHLHelpers.setPNBPhase("PLACE", "Auto Break enabled alongside Place") end
    env.ChliseHubBreakGeneration += 1
    local gen = env.ChliseHubBreakGeneration
    breakGui.Enabled = false
    _CHLHelpers.breakStatusText("ON | "..#tiles.." tile | "..breakMode.." | "..breakSpeed.."ms")

    task.spawn(function()
        local idx = 1
        local failures = {}
        local lastBreak = {}
        local reason = "Stop"
        local ok, err = pcall(function()
            while _CHLHelpers.breakAlive(gen) do
                if dropPause or guardPaused then
                    task.wait(0.07)
                    continue
                end
                -- Recompute absolute break tiles each pass, while preserving
                -- the user's selected relative offsets and active toggle.
                local oldX = breakAnchor and breakAnchor.x
                local oldY = breakAnchor and breakAnchor.y
                local oldWorld = breakAnchorWorld
                tiles = _CHLHelpers.breakList()
                if breakAnchor and (oldX ~= breakAnchor.x
                    or oldY ~= breakAnchor.y or oldWorld ~= breakAnchorWorld) then
                    idx = 1
                    failures = {}
                    lastBreak = {}
                    _CHLHelpers.breakStatusText("ON | Mengikuti karakter: "
                        .. breakAnchor.x .. "," .. breakAnchor.y)
                end
                if #tiles == 0 then
                    task.wait(0.1)
                elseif running and pnbPhase == "PLACE" then
                    -- Place is working. Do not punch newly placed tiles early.
                    task.wait(0.08)
                else
                local available = {}
                for _, tile in ipairs(tiles) do
                    if _CHLHelpers.breakLayerAt(tile.x,tile.y) then
                        table.insert(available,tile)
                    end
                end
                if #available == 0 then
                    if running then
                        _CHLHelpers.setPNBPhase("PLACE", "all Break grid tiles empty")
                    end
                    for _, tile in ipairs(tiles) do
                        _CHLHelpers.breakDiagnostic(tile, "no_eligible_layer")
                    end
                    task.wait(0.15) -- may be re-planted by Auto Place
                else
                    if idx > #tiles then idx = 1 end
                    local tile = tiles[idx]
                    local k = tostring(tile.x)..","..tostring(tile.y)
                    local layer = _CHLHelpers.breakLayerAt(tile.x,tile.y)
                    if not layer then
                        _CHLHelpers.breakDiagnostic(tile, "not_breakable")
                        idx = idx % #tiles + 1
                    elseif not _CHLHelpers.breakWithinRange(tile.x,tile.y) then
                        if not failures[k] or os.clock() - failures[k] > 2 then
                            print("[AUTO BREAK] out of range", k)
                            failures[k] = os.clock()
                        end
                        idx = idx % #tiles + 1
                        task.wait(0.1)
                    else
                        local t0 = os.clock()
                        local outcome = _CHLHelpers.breakOnce(tile, gen)
                        if outcome == "broke" then
                            lastBreak[k] = os.clock()
                            -- The two UI sliders describe minimum intervals,
                            -- not two sequential waits added together.
                            print("[AUTO BREAK BROKE]", k)
                        elseif outcome == "changed" then
                            print("[BREAK UPDATED BY OTHER ACTION]",k)
                        elseif outcome == "error" or outcome == "no_punch" then
                            reason = outcome
                            _CHLHelpers.breakStop()
                            break
                        end
                        local remaining = _CHLHelpers.breakLayerAt(tile.x,tile.y)
                        if breakMode == "Bergantian" or not remaining then
                            idx = idx % #tiles + 1
                        end
                        local targetDelay = breakSpeed/1000
                        if outcome == "broke" then
                            targetDelay = math.max(targetDelay, breakAfter/1000)
                        end
                        local rest = targetDelay - (os.clock() - t0)
                        if rest > 0 then task.wait(rest) end
                    end
                end
                end -- gated BREAK phase
            end
        end)
        if not ok then reason = "Error: "..tostring(err); warn(reason) end
        if env.ChliseHubBreakGeneration == gen then breakRunning = false end
        _CHLHelpers.breakStatusText("OFF | "..reason)
        _CHLHelpers.breakResetToggle()
    end)
end

breakToggle = BreakBox:Toggle({
    Title = "Auto Break",
    Desc = "Native punch | grid 5x5 ikut karakter | tanpa reset",
    Value = false,
    Callback = function(on)
        if breakSwitching then return end
        if on then _CHLHelpers.startBreak() else
            env.ChliseHubPNBHome=nil
            _CHLHelpers.breakStop(); _CHLHelpers.breakStatusText("OFF")
        end
    end
})

-- v1.0.148: manual switch for the level-2 punch (compare Real vs Potassium).
BreakBox:Toggle({
    Title = "Punch Level 2 (Potassium)",
    Desc = "Punch pakai identity 2. ON jika muncul 'Cannot require'",
    Value = punchAsGame,
    Callback = function(on)
        punchAsGame = on == true
        env.ChliseHubPunchAsGame = punchAsGame
        local getId = getthreadidentity or get_thread_identity or getidentity
        local setId = setthreadidentity or set_thread_identity or setidentity
        local idNow = type(getId) == "function" and select(2, pcall(getId)) or "?"
        print("[AUTO BREAK] Punch Level 2", punchAsGame and "ON" or "OFF",
            "| identity now", tostring(idNow),
            "| setthreadidentity", type(setId) == "function" and "ada" or "TIDAK ADA")
    end
})

breakStatus = BreakBox:Paragraph({
    Title = "Status Auto Break",
    Desc = "OFF | Grid belum dipilih"
})
env.ChliseHubRotationPNB={
 startCollect=function()
  local b=env.ChliseHubCollectBridge
  return type(b)=="table" and type(b.start)=="function" and b.start()
 end,
 stopCollect=function()
  local b=env.ChliseHubCollectBridge
  if b and type(b.stop)=="function" then b.stop() end
 end,
 startBreak=function() _CHLHelpers.startBreak();return breakRunning end,
 stopBreak=function() _CHLHelpers.breakStop() end,
 startPlace=function() _CHLHelpers.startAuto();return running end,
 stopPlace=function() _CHLHelpers.stopAuto() end,
 placeRunning=function() return running end,
 breakRunning=function() return breakRunning end,
 collectRunning=function()
  local b=env.ChliseHubCollectBridge
  return type(b)=="table" and type(b.running)=="function"
   and b.running() or false
 end,
 actionableLoot=function(blockId)
  local b=env.ChliseHubCollectBridge
  if not b or type(b.actionableLoot)~="function" then return nil,nil end
  return b.actionableLoot(blockId)
 end,
 gridBlocks=function(blockId)
  local n=0
  for _,tile in ipairs(_CHLHelpers.breakList()) do
   local fg,bg=_CHLHelpers.breakTileAt(tile.x,tile.y)
   if fg==blockId or bg==blockId then n+=1 end
  end
  return n
 end
}

--==================================================

do
 local mount=(function()
return function(d)
 local env,H,refs,db,player=d.env,d.H,d.refs,d.db,d.player
 local r={active=false,status='OFF',pending=false,walking=false}
 local mode=d.config.PNB and d.config.PNB.bfgCollectMode=='walk' and 'walk' or 'remote'
 local walkTrip=(function()
return function(a,target,home,live)
 local picked=false
 if not live() then return false,'cancelled',false end
 local ok,reached,why=pcall(function()
  local moved,reason=a.navigate(target.x,target.y,live)
  if not moved then return false,reason end
  if live() then
   local deadline=a.clock()+3
   repeat
    if not a.find(target.uid) then picked=true;break end
    a.wait(.1)
   until not live() or a.clock()>=deadline
  end
  return true
 end)
 if not live() then return false,'cancelled',false end
 local back,returned,reason=pcall(a.navigate,home.x,home.y,live)
 if not live() then return false,'cancelled',false end
 if not back or not returned or not a.atHome(home) then return false,tostring(reason or returned or 'return failed'),false end
 if not ok or not reached then return false,tostring(why or reached or 'route failed'),true end
 return picked,picked and 'collected' or 'pickup timeout',true
end

end)()
 env.ChliseHubBFGRuntime=r
 local owner=env.ChliseHubBootGuard
 local toggle,status,cleanup,worldKey,modeControl
 local function tr(id,en)return d.config.Language=='en' and en or id end
 local function report(text)r.status=text;if status then status:SetDesc(text)end end
 function r.valid(id)
  return r.active and r.id==id and env.ChliseHubBFGRuntime==r and env.ChliseHubBootGuard==owner
   and owner.state~='stopped' and refs.worldKey()==worldKey and player:GetAttribute('MagRemoteItem')==id
   and H.countItem(5640)>0
 end
 function r.stop(reason)
  local was=r.active;r.active=false
  if env.ChliseHubBFGTravelActive==r then env.ChliseHubBFGTravelActive=nil end
  if was then d.pnb.stopPlace();d.pnb.stopBreak();d.pnb.stopCollect() end
  if cleanup then cleanup();cleanup=nil end
  if toggle then toggle:Set(false,false) end
  report(reason or 'OFF')
 end
 function r.place(x,y,id,token)
  local function fail(why)r.failure=why;return false,why end
  if r.pending or not r.valid(id) or not H.activeToken(token) then return fail(tr('Remote Magplant terputus','Magplant Remote disconnected')) end
  r.pending=true
  local ok,reply,message,kind=pcall(r.call,'MagPlant','build',x,y)
  r.pending=false
  if not ok then return fail(tr('Respons Magplant tidak pasti; periksa tile sebelum lanjut','Magplant response uncertain; check the tile before continuing')) end
  if not r.valid(id) or not H.activeToken(token) then return fail(tr('BFG dihentikan / world berubah','BFG stopped / world changed')) end
  if kind~='built' then return fail(tostring(message or (type(reply)=='string' and reply) or tr('Magplant menolak pemasangan / stok habis','Magplant rejected placement / stock empty'))) end
  local deadline=os.clock()+2
  repeat
   if not r.valid(id) or not H.activeToken(token) then return false,'Stopped' end
   if H.tileAt('fg',x,y)==id then
    env.ChliseHubPlaceAt=env.ChliseHubPlaceAt or {}
    env.ChliseHubPlaceAt[tostring(x)..','..tostring(y)]=os.clock()
    return true,'Magplant build confirmed'
   end
   task.wait(.05)
  until os.clock()>=deadline
  return fail(tr('Pemasangan Magplant belum terkonfirmasi','Magplant placement was not confirmed'))
 end
 function r.start()
  if r.active or r.pending or r.walking then return false end
  if d.busy() or d.pnb.placeRunning() or d.pnb.breakRunning() or d.pnb.collectRunning() then
   report(tr('Matikan aktivitas lain sebelum Auto BFG','Stop other activities before Auto BFG'));return false
  end
  local id=player:GetAttribute('MagRemoteItem');local item=id and db[id]
  if H.countItem(5640)<1 or not item then report(tr('Ambil Magplant Remote yang terhubung dahulu','Get a linked Magplant Remote first'));return false end
  if item.kind=='seed' or item.background or not H.breakableId(id) then report(tr('Auto BFG membutuhkan block, bukan seed atau background','Auto BFG requires blocks, not seeds or background'));return false end
  local tiles=H.selectedTileSnapshot()
  if not tiles or #tiles==0 then report(tr('Pilih Grid Place dahulu','Choose the Place Grid first'));return false end
  local body=H.getState()
  if not body or body.dead or not body.grounded then report(tr('Berdiri di posisi BFG dahulu','Stand at the BFG position first'));return false end
  for _,p in ipairs(tiles)do
   local tile=H.tileAt('fg',p.x,p.y)
   if not H.inRange(body,p.x,p.y) or (tile~=0 and tile~=id) then
    report(tr('Grid BFG terhalang atau di luar jangkauan','BFG grid is occupied or out of range'));return false
   end
  end
  if mode=='walk' then
   if not d.collectOffsets or #d.collectOffsets()==0 then report(tr('Pilih Grid Collect dahulu untuk mode Jalan','Choose the Collect Grid before using Walk mode'));return false end
   if not env.ChliseHubFarmRuntime or not env.ChliseHubFarmRuntime.navigate then report(tr('Navigator belum siap','Navigator is unavailable'));return false end
  end
  local root=H.getUpvaluesSafe(refs.state)[1]
  if not root or not root.Shared or not root.Shared.Net then report(tr('Referensi Magplant belum siap','Magplant references are unavailable'));return false end
  local connected,net=pcall(require,root.Shared.Net)
  if not connected or type(net)~='table' or type(net.call)~='function' then report(tr('Koneksi Magplant belum siap','Magplant connection is unavailable'));return false end
  r.call=net.call;r.id=id;worldKey=refs.worldKey()
  r.home={x=math.floor(body.x),y=math.floor(body.y-.475)}
  r.collectOffsets=mode=='walk' and d.collectOffsets() or nil
  r.failure=nil;r.active=true
  local prepared,undo=pcall(d.prepare,id,mode)
  if not prepared then r.stop(tostring(undo));return false end
  cleanup=undo
  local started,why=pcall(function()
   if mode=='remote' then assert(d.pnb.startCollect(),tr('Auto Collect belum siap','Auto Collect is unavailable')) end
   assert(d.pnb.startPlace(),tr('Auto Place belum siap','Auto Place is unavailable'))
   assert(d.pnb.startBreak(),tr('Auto Break belum siap','Auto Break is unavailable'))
  end)
  if not started then r.stop(tostring(why));return false end
  if toggle then toggle:Set(true,false)end
  report('ON | '..item.name..' | '..#tiles..' tile | Magplant Remote')
  return true
 end
 local function atHome(home)
  local body=H.getState()
  return body and body.grounded and math.floor(body.x)==home.x and math.floor(body.y-.475)==home.y
 end
 local function walkTarget()
  local best,score
  for _,drop in pairs(d.drops() or {})do
   if type(drop)=='table' and type(drop.uid)=='number' and type(drop.x)=='number' and type(drop.y)=='number'
    and (tonumber(drop.n) or 0)>0 and not drop.display and not drop.pending and not drop.taking and drop.armed~=false
    and d.accepts(drop) then
    local x,y=math.floor(drop.x),math.floor(drop.y)
    for _,offset in ipairs(r.collectOffsets)do
     if x==r.home.x+offset.dx and y==r.home.y+offset.dy then
      local distance=math.abs(x-r.home.x)+math.abs(y-r.home.y)
      if not score or distance<score then best={uid=drop.uid,x=x,y=y};score=distance end
      break
     end
    end
   end
  end
  return best
 end
 local function collectTrip(target)
  if r.walking or r.pending or not r.valid(r.id) then return end
  r.walking=true;env.ChliseHubBFGTravelActive=r
  d.pnb.stopPlace();d.pnb.stopBreak();d.pnb.stopCollect()
  report(tr('Collect: berjalan ke drop','Collect: walking to the drop'))
  task.spawn(function()
   local function live()return r.valid(r.id) and not d.busy(true) end
   task.wait(.4)
   local called,picked,why,returned=pcall(walkTrip,{
    navigate=function(x,y,valid)return env.ChliseHubFarmRuntime.navigate(x,y,valid,false)end,
    clock=os.clock,wait=task.wait,find=function()
     for _,drop in pairs(d.drops() or {})do
      if type(drop.x)=='number' and type(drop.y)=='number' and math.floor(drop.x)==target.x and math.floor(drop.y)==target.y
       and not drop.display and (tonumber(drop.n) or 0)>0 and d.accepts(drop) then return drop end
     end
    end,atHome=atHome
   },target,r.home,live)
   r.walking=false
   if env.ChliseHubBFGTravelActive==r then env.ChliseHubBFGTravelActive=nil end
   if not r.active then return end
   if not called or not returned or not live() or not atHome(r.home) then
    r.stop(tr('Collect gagal kembali; BFG tidak dilanjutkan: ','Collect could not return; BFG remains stopped: ')..tostring(called and why or picked));return
   end
   local resumed,err=pcall(function()
    assert(d.pnb.startPlace(),'Auto Place');assert(d.pnb.startBreak(),'Auto Break')
   end)
   if not resumed then r.stop(tostring(err));return end
   r.nextWalk=os.clock()+(picked and 2 or 10)
   report(picked and tr('Collect selesai | Sudah kembali, BFG dilanjutkan','Collected | Returned, BFG resumed')
    or tr('Drop belum terambil | Sudah kembali, coba lagi nanti','Drop not collected | Returned, will retry later'))
  end)
 end
 local group=d.tab:Section({Title='Auto BFG',Box=true,Opened=false})
 group:Paragraph({Title=tr('Cara Pakai','How to Use'),Desc=tr('Pilih Grid Place untuk BFG. Jarak Jauh: Collect mengikuti grid Place. Jalan ke Drop: pilih Grid Collect sendiri; BFG dijeda saat berjalan, lalu dilanjutkan setelah kembali. Filter dan jeda mengikuti PNB. Berhenti saat pindah world atau remote terputus.','Choose the BFG Place Grid. Remote: Collect follows the Place grid. Walk to Drops: choose a separate Collect Grid; BFG pauses while walking and resumes only after returning. Filters and delays use PNB settings. Stops on world change or remote disconnect.')})
 modeControl=group:Dropdown({Title=tr('Mode Collect','Collect Mode'),Values={tr('Jarak Jauh','Remote'),tr('Jalan ke Drop','Walk to Drops')},
  Value=mode=='walk' and tr('Jalan ke Drop','Walk to Drops') or tr('Jarak Jauh','Remote'),Callback=function(value)
   if type(value)=='table' then value=value.Value or value[1] end
   if r.active or r.walking or r.pending then
    if modeControl then modeControl:Set(mode=='walk' and tr('Jalan ke Drop','Walk to Drops') or tr('Jarak Jauh','Remote'),false)end
    report(tr('Matikan BFG sebelum mengubah mode Collect','Stop BFG before changing Collect mode'));return
   end
   mode=(value=='Jalan ke Drop' or value=='Walk to Drops') and 'walk' or 'remote'
   d.config.PNB=d.config.PNB or {};d.config.PNB.bfgCollectMode=mode
   if d.config.AutoSave and d.config.save then pcall(d.config.save,true)end
  end})
 group:Button({Title=tr('Cek Remote','Check Remote'),Callback=function()
  local id=player:GetAttribute('MagRemoteItem')
  report(H.countItem(5640)>0 and id and db[id] and ('Remote: '..db[id].name) or tr('Remote belum terhubung','Remote is not linked'))
 end})
 toggle=group:Toggle({Title='Auto BFG',Value=false,Callback=function(on)if on then if not r.start()then toggle:Set(false,false)end else r.stop('OFF')end end})
 status=group:Paragraph({Title=tr('Status Auto BFG','Auto BFG Status'),Desc='OFF'})
 if type(H.statusAfter)=='function' then H.statusAfter(status,toggle)end
 local last=0
 local connection=game:GetService('RunService').Heartbeat:Connect(function()
  if os.clock()-last<.5 then return end;last=os.clock()
  if not r.active then return end
  if not r.valid(r.id) or d.selected()~=r.id then r.stop(tr('Remote terputus / world berubah','Remote disconnected / world changed'));return end
  if r.walking then return end
  if d.busy() or not d.pnb.placeRunning() or not d.pnb.breakRunning()
   or (mode=='remote' and not d.pnb.collectRunning()) or (mode=='walk' and d.pnb.collectRunning())then
   r.stop(r.failure or tr('BFG berhenti: periksa remote, world, atau status PNB','BFG stopped: check remote, world or PNB status'));return
  end
  if mode=='walk' then
   if not atHome(r.home) then r.stop(tr('Posisi BFG berubah; nyalakan kembali dari posisi baru','BFG position changed; enable again at the new position'));return end
   if not r.pending and os.clock()>=(r.nextWalk or 0) then
    local target=walkTarget();if target then collectTrip(target)end
   end
  end
 end)
 local destroyConnection
 function r.destroy()
  r.stop('OFF');connection:Disconnect()
  if destroyConnection then destroyConnection:Disconnect();destroyConnection=nil end
 end
 if d.window and d.window.Gui then destroyConnection=d.window.Gui.Destroying:Connect(r.destroy) end
 return r
end
end)()
 mount({env=env,H=_CHLHelpers,refs=refs,db=db,player=player,config=config,window=Window,tab=PlaceTab,pnb=env.ChliseHubRotationPNB,
 selected=function()return selectedId end,
 busy=function(travelling)
  if config.Paused or (refs.eventBusy and refs.eventBusy()) or (not travelling and env.ChliseHubMovementOwner) or env.ChliseHubReturnMoving
   or env.ChliseHubShopTransferPending or env.ChliseHubSeedSurplusTransferPending or env.ChliseHubVendingTransferPending then return true end
  for _,name in ipairs({'ChliseHubFarmRuntime','ChliseHubWorkerRuntime','ChliseHubWorldBuilder','ChliseHubWorldAction',
   'ChliseHubPremiumRotation','ChliseHubSurgeryRuntime','ChliseHubShopRuntime','ChliseHubVendingRuntime'})do
   local other=env[name]
   local running=other and (name=='ChliseHubFarmRuntime' and other.workRunning or other.running)
   if other and (other.active or other.working or other.pending or other.enabled
    or (type(running)=='function' and running())) then return true end
  end
  return false
 end,
 collectOffsets=function()return env.ChliseHubCollectBridge.snapshotGrid()end,
 drops=function()return _CHLHelpers.getDrops()end,
 accepts=function(drop)return env.ChliseHubCollectBridge.accepts(drop)end,
 prepare=function(id,mode)
  local bridge=assert(env.ChliseHubCollectBridge)
  local priorCollect=bridge.snapshotGrid()
  local priorBreak={};for k,v in pairs(breakSelected)do priorBreak[k]=table.clone(v)end
  local priorId=selectedId
  local priorReturn=env.ChliseHubAutoReturnEnabled
  env.ChliseHubAutoReturnEnabled=false
  local offsets={};for _,v in pairs(selectedOffsets)do offsets[#offsets+1]=table.clone(v)end
  selectedId=id
  table.clear(breakSelected)
  for _,v in ipairs(offsets)do breakSelected[_CHLHelpers.breakKey(v.dx,v.dy)]=table.clone(v)end
  if mode~='walk' then bridge.applyWorldGrid(offsets)end
  _CHLHelpers.breakRefreshGrid()
  return function()
   env.ChliseHubAutoReturnEnabled=priorReturn
   selectedId=priorId
   table.clear(breakSelected);for k,v in pairs(priorBreak)do breakSelected[k]=v end
   bridge.applyWorldGrid(priorCollect)
   _CHLHelpers.breakRefreshGrid()
  end
 end})
end

-- Rotation shares the existing native Farm / Place / Break / Collect engines.
-- Disabled by default: current v1.0.30 farm behavior is preserved until enabled.
local rotation={enabled=false,mode="farm",blockId=nil,threshold=200,
    home=nil,started=0,emptySince=nil,previousPlaceId=nil,navFails=0,
    settleStarted=nil,
    selectedSeed=tonumber(config.Rotation.seedId),
    selectedBlock=tonumber(config.Rotation.blockId),tookOver=false,
    lastStock=nil,lastGrid=nil,lastLoot=nil,lastProgress=0,
    lastReport=0,lastRestart=0,quietSince=nil,
    lastLootScanAt=0,cachedLoot=nil,cachedNearby=nil,
    -- Low-soil seed drop: when <= lowSoilSpots planting spots remain in the
    -- whole world, the whole seed stack is dropped at the saved Drop Seed
    -- point once it reaches seedDropMinExcess (also checked before PNB).
    lowSoilSpots=20,seedDropMinExcess=50}
    rotation.dropConfig=function()
        local production=env.ChliseHubDirtProduction
        return production and production.dropConfig or env.ChliseHubSavedAutoDrop
    end
--==================================================
-- V68 AUTO FARM | Native Plant / Mature Harvest / Collect
--==================================================
-- Local experiment: native item-maxed bubble triggers full-stack handling.
-- No periodic inventory scan is installed by this listener.
do
    local flags={}
    _CHLHelpers.maxedFlags=flags
    _CHLHelpers.itemMaxed=function(id)
        if not id or not flags[id] then return false end
        -- Revalidate only an already signalled item; planting/drop may have
        -- consumed it since the bubble. Never keep a stale full flag.
        if _CHLHelpers.countItem(id)<200 then flags[id]=nil;return false end
        return true
    end
    local found=false
    local sources={}
    if type(refs.state)=="function" then sources[#sources+1]=refs.state end
    if type(filtergc)=="function" then
        local ok,list=pcall(filtergc,"function",{Name="updateDrops"},false)
        if ok and type(list)=="table" then
            for _,fn in ipairs(list) do sources[#sources+1]=fn end
        end
    end
    for _,fn in ipairs(sources) do
        for _,root in pairs(debug.getupvalues(fn)) do
            if type(root)=="table" and type(rawget(root,"invUI"))=="table"
                and type(root.invUI.bubble)=="function" and type(root.inv)=="table" then
                local ui=root.invUI
                -- Restore our older wrapper before installing a new generation.
                local old=env.ChliseHubMaxedMonitor
                if old and old.ui==ui and ui.bubble==old.wrapper then ui.bubble=old.original end
                local original=ui.bubble
                local wrapper
                wrapper=function(...)
                    for _,arg in ipairs({...}) do
                        if type(arg)=="string" and string.find(string.lower(arg),"item maxed",1,true) then
                            local ids={tonumber(config.Rotation.seedId),tonumber(config.Rotation.blockId),
                                tonumber(config.Farm.seedId),tonumber(config.Farm.blockId)}
                            local seen={}
                            for _,id in pairs(ids) do
                                if id and not seen[id] then
                                    seen[id]=true
                                    local ok,n=pcall(root.inv.count,root.inv,id)
                                    if ok and type(n)=="number" then
                                        flags[id]=n>=200 or nil
                                        print("[LOCAL ITEM MAXED] ID",id,"stock",n,"full",flags[id]==true)
                                    end
                                end
                            end
                        end
                    end
                    return original(...)
                end
                ui.bubble=wrapper
                env.ChliseHubMaxedMonitor={ui=ui,original=original,wrapper=wrapper}
                found=true
                break
            end
        end
        if found then break end
    end
    if found then
        print("[LOCAL ITEM MAXED] EVENT MODE READY | waits for actual refused pickup bubble")
    else
        -- Preserve existing executor compatibility when the native event is unavailable.
        _CHLHelpers.itemMaxed=function(id) return id~=nil and _CHLHelpers.countItem(id)>=200 end
        print("[ITEM MAXED] Native bubble unavailable; inventory detection retained")
    end
end
-- Local-register safeguard: Farm lives in its OWN function proto, not the
-- 5,000-line outer chunk. Its nested BFS and movement closures cannot
-- consume registers from the outer chunk.
do
    local function initializeAutoFarmV68()
    env.ChliseHubDirectPhysics=nil
    env.ChliseHubFarmGeneration=(env.ChliseHubFarmGeneration or 0)+1
    local gen=env.ChliseHubFarmGeneration
    env.ChliseHubBuilderTravel=nil
    if env.ChliseHubDirtProduction and env.ChliseHubDirtProduction.generation~=gen then
        env.ChliseHubDirtProduction=nil
    end
    local active=false
    local plantOn=config.Farm.plantOn~=false
    local harvestOn=config.Farm.harvestOn~=false
    local collectOn=config.Farm.collectOn~=false
    local seedId=tonumber(config.Farm.seedId)
    local farmBlockOnly=config.Farm.blockOnly==true
    local farmBlockId=tonumber(config.Farm.blockId)
    local cropBlockId,cropDrop -- defined after tree metadata; used by earlier Touch Collect
    -- v1.0.168: fixed speeds (sliders removed; old saved values ignored)
    local plantMs=180
    local harvestMs=220
    config.Farm.plantMs=nil;config.Farm.harvestMs=nil
    local planted,harvested=0,0
    local treeData,treeWorld,punch=nil,nil,nil
    local treeMode,treeStampKey="idx","p"
    local observedTrees={}
    local existingCropAtStart={}
    local harvestAuditAt=0
    -- Native tree timestamps let us schedule maturity rather than scan
    -- every time Harvest / Collect alternates. Full audit is a safety fallback
    -- for trees placed by other players or server updates we did not observe.
    local harvestScanAt=0
    local harvestScanSeed=nil
    local harvestReadyFound=false
    local orderedHarvestGoal=nil -- ONE harvest goal, bottom row first, left to right
    local readyTree -- forward declaration: continuous movement calls it before definition
    local scanAfter=0
    local nextAction=0
    local collectOwned=false
    local ownRun=0
    local farmWorldFG=nil
    function _CHLHelpers.sameWorldSession(expected)
        return expected~=nil and expected==rawget(world,"fg") and not _CHLHelpers.worldPickerVisible()
    end
    function _CHLHelpers.airRobinsonSpeed(item)
        return 7.2*(tonumber(item and item.speed) or 1.33)
    end
    local alive
    local lastStatus,lastStatusAt=nil,0
    local rotationPlantCheckAt=0
    local rotationPlantExhausted=false
    local farmFullDropRetryAt=0
    local farmSpotsAt,farmSpotsNone=0,false
    local lastUIStatusAt=0
    local lastRotationLogAt=0
    local toggle,statusUI
    local rotationToggle,rotationSwitching=nil,false
    local rotationRequestStop=nil
    local seedDropdown=nil
    local refreshSeedChoices
    local nextSeedLookup,nextHarvestLookup=0,0

    -- Touch-only Farm collector: no TakeDrop remote, no PNB collect bridge.
    -- A bounded local path is required before any input can be issued.
    local touchOwner={}
    local touchMenu,touchOriginal,touchWrapper=nil,nil,nil
    local touchInput={left=false,right=false,jump=false,down=false}
    local touchActive=false
    local touchLast=0
    local touchCooldown={}
    local touchCount=0
    local roamOn=config.Farm.roamOn~=false
    local roamLast=0
    local roamCooldown={}
    local failedEdges={}
    local edgeFailures={}
    local navFailures={}
    local preferredDir=1 -- continue one direction across a row before turning back
    local phase="plant" -- one complete work phase before advancing
    local refill=nil -- {mode="pickup"/"return",home={x,y},target=drop,attempts}
    local refillRetryAt=0
    local lastPlantLocation=nil
    local moveFarmAction=nil -- callback runs IN the movement loop, without braking
    function rotation.harvestFull()
        local block=rotation.enabled and rotation.selectedBlock or (cropBlockId and cropBlockId())
        return (block and _CHLHelpers.countItem(block)>=200)
            or (seedId and _CHLHelpers.countItem(seedId)>=200) or false
    end
    function rotation.harvestBlocked()
        return rotation.farmDropping==true
            or (rotation.enabled and rotation.mode~="farm")
            or rotation.harvestFull()
    end
    local plantPending=nil
    local harvestPending=nil
    -- One row sweep, never per-tree navigation or global scan during movement.
    local harvestSweep={active=false,row=nil,dir=1,
        pulseStart=0,slowCycle=0.19,slowOn=0.19}
    -- Growblox native feet equipment. Bind via world.ride closure only;
    -- never search getgc per tick or guess a network remote.
    local tractor={checked=false,id=nil,gear=nil,worn=nil,ours=false,
        previousFeet=nil,active=false,reported=false}
    function tractor.discover()
        if tractor.checked then return tractor.gear~=nil end
        tractor.checked=true
        for id,item in pairs(db) do
            if type(item)=="table" and item.name=="Dear John Tractor"
                and item.ride=="tractor" and _CHLHelpers.countItem(tonumber(id))>0 then
                if tractor.id then
                    print("[TRACTOR] Multiple valid IDs, automation disabled")
                    return false
                end
                tractor.id=tonumber(id)
            end
        end
        if not tractor.id then return false end
        local ride=rawget(world,"ride")
        if type(ride)~="function" then
            print("[TRACTOR] Native world.ride unavailable; fist fallback")
            return false
        end
        local found=nil
        for _,v in ipairs(_CHLHelpers.getUpvaluesSafe(ride)) do
            if type(v)=="table"
                and type(rawget(v,"onWear"))=="function"
                and type(rawget(v,"isWorn"))=="function" then
                if found and found~=v then
                    print("[TRACTOR] Equipment hooks ambiguous")
                    return false
                end
                found=v
            end
        end
        if not found then
            print("[TRACTOR] Native onWear/isWorn hooks not found")
            return false
        end
        -- Both native methods must close over the same worn-slots table.
        local seen={}
        for _,v in ipairs(_CHLHelpers.getUpvaluesSafe(rawget(found,"onWear"))) do
            if type(v)=="table" and v~=world and v~=db then
                seen[v]=true
            end
        end
        local worn=nil
        for _,v in ipairs(_CHLHelpers.getUpvaluesSafe(rawget(found,"isWorn"))) do
            if type(v)=="table" and seen[v] and v~=world and v~=db
                and (rawget(v,"feet")==nil or type(rawget(v,"feet"))=="number") then
                if worn and worn~=v then
                    print("[TRACTOR] Worn slot ambiguous")
                    return false
                end
                worn=v
            end
        end
        if not worn then
            print("[TRACTOR] Worn feet state not verifiable")
            return false
        end
        tractor.gear=rawget(found,"onWear")
        tractor.worn=worn
        print("[TRACTOR] READY | id",tractor.id,
            "| bag",_CHLHelpers.countItem(tractor.id),"| current feet",rawget(worn,"feet"))
        return true
    end
    function tractor.unequip(reason)
        if not tractor.gear or not tractor.id or not tractor.worn then return false end
        if rawget(tractor.worn,"feet")~=tractor.id then
            tractor.active=false;tractor.ours=false
            return true
        end
        -- onWear toggles the already-worn item off, as the native UI does.
        local ok,err=pcall(tractor.gear,tractor.id)
        if not ok then
            warn("[TRACTOR] Unequip failed",err)
            return false
        end
        local off=rawget(tractor.worn,"feet")~=tractor.id
        if off then
            tractor.active=false
            tractor.ours=false
            print("[TRACTOR] UNEQUIP |",reason)
        else
            warn("[TRACTOR] Unequip not confirmed |",reason)
        end
        return off
    end
    function tractor.equip()
        if not rotation.enabled or rotation.mode~="farm"
            or phase~="harvest" or not tractor.discover() then return false end
        if _CHLHelpers.countItem(tractor.id)<=0 then return false end
        if rawget(tractor.worn,"feet")==tractor.id then
            tractor.active=true
            return true
        end
        local previous=rawget(tractor.worn,"feet")
        if previous then
            local ok=pcall(tractor.gear,previous)
            if not ok or rawget(tractor.worn,"feet")==previous then
                warn("[TRACTOR] Could not remove prior feet; fist fallback")
                return false
            end
        end
        local ok,err=pcall(tractor.gear,tractor.id)
        if not ok or rawget(tractor.worn,"feet")~=tractor.id then
            warn("[TRACTOR] Equip not confirmed",err)
            if previous and not rawget(tractor.worn,"feet") then
                pcall(tractor.gear,previous)
            end
            return false
        end
        tractor.ours=true
        tractor.previousFeet=previous
        tractor.active=true
        print("[TRACTOR] EQUIPPED | id",tractor.id,
            "| native slow movement and tree harvest")
        return true
    end

    local plantRetries={}
    local phaseActionLast=0
    local plantSweep={row=nil,ceiling=nil,dir=1,cursor=nil,lo=nil,hi=nil,
        skipped={},missed={},quickRetries={},attempts=0,doneRows=0,
        auditWait=0,auditAttempts=0,
        -- Pipelined Plant: placed tiles awaiting native FG confirmation.
        inflight={},pending={}}
    -- Temporary world-scoped route failure cache survives Farm toggle OFF/ON.
    -- It expires automatically, allowing retry after world terrain changes.
    local unreachable=env.ChliseHubFarmUnreachable
    if type(unreachable)~="table" or unreachable.world~=world then
        unreachable={world=world,tiles={},rows={}}
        env.ChliseHubFarmUnreachable=unreachable
    end
    local function routeSkipped(x,y)
        if plantSweep.deferredLoot and plantSweep.deferredLoot[y*world.w+x] then return true end
        local now=os.clock()
        return (unreachable.rows[y] or 0)>now
            or (unreachable.tiles[y*world.w+x] or 0)>now
    end
    local idleUntil=0
    local touchHome=nil
    local touchWorld=nil
    local function touchRelease()
        if (phase=="plant" or phase=="harvest" or phase=="collect" or env.ChliseHubVelocityTouch~=false) and type(env.ChliseHubDirectPhysics)=="table" then
            env.ChliseHubDirectPhysics.vx=0
        end
        touchInput.left=false;touchInput.right=false
        touchInput.jump=false;touchInput.down=false
    end
    -- Both direct flight and harvest speed are restored on stop/PNB handoff.
    local directRestore=function() end
    local restoreHarvestSpeed=function() end
    local function touchUnhook()
        restoreHarvestSpeed()
        directRestore()
        touchRelease()
        touchActive=false
        if touchMenu and touchOriginal and touchWrapper then
            pcall(function()
                if rawget(touchMenu,"isDown")==touchWrapper then
                    rawset(touchMenu,"isDown",touchOriginal)
                end
            end)
        end
        if env.ChliseHubMovementOwner==touchOwner then
            env.ChliseHubMovementOwner=nil
        end
        touchMenu,touchOriginal,touchWrapper=nil,nil,nil
    end
    local function touchLive(run)
        -- Direct session check: independent of forward-declared callbacks.
        -- env.ChliseHubDirectTestRun: standalone Direct Nav test session
        -- (FarmRuntime.directTest) while Auto Farm itself is OFF.
        return (active or env.ChliseHubDirectTestRun==run
            or (env.ChliseHubDirtProduction and env.ChliseHubDirtProduction.run==run
                and env.ChliseHubDirtProduction.live())
            or (env.ChliseHubBuilderTravel and env.ChliseHubBuilderTravel.run==run
                and env.ChliseHubBuilderTravel.live()))
            and env.ChliseHubFarmGeneration==gen and ownRun==run
            and (not active or _CHLHelpers.sameWorldSession(farmWorldFG))
            and not dropPause and not guardPaused
            and not running and not breakRunning
            and (not collectEnabled
                or (env.ChliseHubBuilderTravel and env.ChliseHubBuilderTravel.run==run)
                or (env.ChliseHubDirtProduction and env.ChliseHubDirtProduction.run==run))
            and env.ChliseHubMovementOwner==touchOwner
            and not (env.ChliseHubDropRuntime and env.ChliseHubDropRuntime.moving
                and env.ChliseHubDropRuntime.moving())
    end
    local function touchHook()
        _CHLHelpers.hitchMark("touchHook")
        if env.ChliseHubMovementOwner and env.ChliseHubMovementOwner~=touchOwner then
            return false,env.ChliseHubMove.busyText()
        end
        if touchMenu and touchWrapper and rawget(touchMenu,"isDown")==touchWrapper then
            touchActive=true
            return true
        end
        -- v1.0.132 FREEZE FIX: getgc(true) walks the WHOLE Lua heap (a
        -- visible freeze). It ran on EVERY re-hook, i.e. after every Direct
        -- trip / settle. The controller is now cached across unhooks.
        local controller=nil
        local cached=env.ChliseHubTouchController
        if type(cached)=="table" and type(rawget(cached,"isDown"))=="function"
            and type(rawget(cached,"KEYS"))=="table" then
            controller=cached
        end
        if not controller then
            if type(getgc)~="function" then return false,"getgc unavailable" end
            local ok,objects=pcall(getgc,true)
            if not ok or type(objects)~="table" then return false,"getgc failed" end
            local matches={}
            for _,v in pairs(objects) do
                if type(v)=="table" and type(rawget(v,"isDown"))=="function"
                    and type(rawget(v,"KEYS"))=="table" then
                    matches[#matches+1]=v
                end
            end
            if #matches~=1 then return false,"Ambiguous movement controllers: "..#matches end
            controller=matches[1]
            env.ChliseHubTouchController=controller
            print("[AUTO FARM] touch controller cached (one-time GC scan)")
        end
        local original=rawget(controller,"isDown")
        local function intercept(saved,key,...)
            if touchActive and env.ChliseHubMovementOwner==touchOwner then
                if key=="keyLeft" then return touchInput.left end
                if key=="keyRight" then return touchInput.right end
                if key=="keyJump" then return touchInput.jump end
                if key=="keyDown" then return touchInput.down end
            end
            return original(saved,key,...)
        end
        if not pcall(rawset,controller,"isDown",intercept) then
            return false,"Could not install native movement hook"
        end
        touchMenu,touchOriginal,touchWrapper=controller,original,intercept
        env.ChliseHubMove.claim(touchOwner,"Farm/Rotasi/DF",function() pcall(touchUnhook) end)
        touchActive=true
        return true
    end
    local function touchPosition()
        local state=_CHLHelpers.getState()
        if not state or state.dead then return nil end
        return state,math.floor(state.x),math.floor(state.y-0.475)
    end
    -- Native physics is read from the state closure, without re-scanning getgc.
    -- Fallback values come from the user's standalone executor V3 output.
    local farmPhysics={HW=0.3,H=0.95,TS=32,GRAV=55,
        JUMP=19.8997487421324,SPEED=7.2,ACCEL=36,AIR_ACCEL=22,
        DECEL=48,AIR_DECEL=17,source="verified scanner fallback"}
    local nativeHarvestSpeedTable=nil
    local originalHarvestSpeed=nil
    local harvestSpeed=3.5 -- ONLY within 2 tiles AHEAD of a ready tree.
    local nearHarvestSpeed=harvestSpeed -- Preserve near-tree speed.
    local appliedHarvestSpeed=nil
    restoreHarvestSpeed=function()
        if nativeHarvestSpeedTable and originalHarvestSpeed~=nil then
            nativeHarvestSpeedTable.SPEED=originalHarvestSpeed
            originalHarvestSpeed=nil
            appliedHarvestSpeed=nil
        end
    end
    local function useHarvestSpeed()
        if not nativeHarvestSpeedTable then return end
        local current=rawget(nativeHarvestSpeedTable,"SPEED")
        if originalHarvestSpeed==nil then
            if type(current)~="number" or current<=0 then return end
            originalHarvestSpeed=current
        end
        -- Start Harvest at normal native movement speed.
        local wanted=originalHarvestSpeed
        if appliedHarvestSpeed~=wanted then
            nativeHarvestSpeedTable.SPEED=wanted
            appliedHarvestSpeed=wanted
        end
    end
    -- Lightweight forward lookahead: slow only within two tiles of a
    -- READY crop in the current direction. No additional world scans.
    local function adjustHarvestSpeedNearTree(state,row)
        if not nativeHarvestSpeedTable or originalHarvestSpeed==nil
            or not state or not seedId then return end
        local px=state.x
        local dir=harvestSweep.active and harvestSweep.dir
            or (orderedHarvestGoal and (orderedHarvestGoal.x+0.5>=px and 1 or -1))
            or preferredDir
        local center=math.floor(px)
        local near=false
        for offset=0,3 do
            local x=center+offset*dir
            local ahead=((x+0.5)-px)*dir
            if x>=0 and x<world.w and ahead>=-0.05 and ahead<=2
                and _CHLHelpers.tileAt("fg",x,row)==seedId and readyTree(x,row) then
                near=true
                break
            end
        end
        local wanted=near and math.min(originalHarvestSpeed,nearHarvestSpeed)
            or originalHarvestSpeed
        if wanted~=appliedHarvestSpeed then
            nativeHarvestSpeedTable.SPEED=wanted
            appliedHarvestSpeed=wanted
        end
    end
    do
        local getups=debug and debug.getupvalues
        if type(getups)=="function" then
            local ok,values=pcall(getups,refs.state)
            if ok and type(values)=="table" then
                for _,candidate in pairs(values) do
                    if type(candidate)=="table"
                        and type(rawget(candidate,"HW"))=="number"
                        and type(rawget(candidate,"H"))=="number"
                        and type(rawget(candidate,"TS"))=="number" then
                        for key in pairs(farmPhysics) do
                            local v=rawget(candidate,key)
                            if type(v)=="number" and v==v and v>0 then
                                farmPhysics[key]=v
                            end
                        end
                        farmPhysics.source="native state upvalue"
                        if type(rawget(candidate,"SPEED"))=="number" then
                            nativeHarvestSpeedTable=candidate
                        end
                        break
                    end
                end
            end
        end
        print("[AUTO FARM PHYSICS]",farmPhysics.source,
            "| tile px",farmPhysics.TS,
            "| half width",farmPhysics.HW,
            "| height",farmPhysics.H,
            "| gravity",farmPhysics.GRAV,
            "| jump",farmPhysics.JUMP)
    end
    -- A gate/entrance is sometimes marked solid in ItemDB even while
    -- the current world lets this player pass. Ask the native world state.
    -- Unknown permissions always remain blocked, never force through.
    local function farmPassable(x,y)
        if x<0 or y<0 or x>=world.w or y>=world.h then return false end
        local item=db[_CHLHelpers.tileAt("fg",x,y) or 0]
        if not item then return true end
        if item.deadly or item.hurts or item.laser then return false end
        if item.combiner then
            local fn=rawget(world,"combinerShut")
            if type(fn)~="function" then return false end
            local ok,closed=pcall(fn,x,y)
            return ok and closed==false
        end
        if item.vip then
            local fn=rawget(world,"vipMay")
            if type(fn)~="function" then return false end
            local ok,allowed=pcall(fn,x,y)
            return ok and allowed==true
        end
        if item.entrance or item.gate then
            local sws=rawget(world,"switches")
            local sw=type(sws)=="table" and sws[y*world.w+x]
            if item.gate then return sw and sw.off==true or false end
            if sw and sw.public then return true end
            local areas=rawget(world,"areas")
            local may=areas and areas.mayBuild
            if type(may)~="function" then return false end
            local ok,allowed=pcall(may,world.lock,x,y)
            return ok and allowed==true
        end
        if item.platform==true or item.kind=="seed" then return true end
        return item.solid~=true
    end
    _CHLHelpers.farmPassable=farmPassable
    -- Native state.y is at the character's feet. Check all tiles touched
    -- by the HW/H rectangular hitbox, not merely the central tile.
    local function farmBodyClear(centerX,feetY,pad)
        local hw=farmPhysics.HW+(pad or 0)
        local top=math.floor(feetY-farmPhysics.H-(pad or 0)+0.001)
        local bottom=math.floor(feetY-0.001)
        for ty=top,bottom do
            for tx=math.floor(centerX-hw),math.floor(centerX+hw) do
                if not farmPassable(tx,ty) then return false end
            end
        end
        return true
    end
    local function touchGround(x,y)
        if x<0 or y<0 or x>=world.w or y+1>=world.h then return false end
        if not farmBodyClear(x+0.5,y+0.999,0.025) then return false end
        local below=db[_CHLHelpers.tileAt("fg",x,y+1) or 0]
        return type(below)=="table" and (below.solid==true or below.platform==true)
            and not below.deadly and not below.hurts and not below.laser
    end
    -- v1.0.112: a 1-tile hole in a row (open air, ground on both sides)
    -- is crossed with a short jump inside the row sweep instead of ending
    -- the sweep and flying over it with Direct Nav.
    local hopFails={}
    -- A walkable tile the item DB does not mark solid (e.g. X98 Y35 in the
    -- 13:31 log) is crossed by WALKING; only a truly empty tile under the
    -- row (fg 0) is a hole worth a hop.
    local function touchFloorAnyway(x,y)
        local id=_CHLHelpers.tileAt("fg",x,y+1)
        local it=id and id~=0 and db[id]
        return it and not it.deadly and not it.hurts and not it.laser
            and farmBodyClear(x+0.5,y+0.999,0.025) and true or false
    end
    local function touchGap(x,y)
        if x<=0 or x>=world.w-1 or y<0 or y+1>=world.h then return false end
        if touchGround(x,y) then return false end
        if env.ChliseHubGapHop==true
            and (tonumber(hopFails[y*world.w+x]) or 0)>=2 then return false end
        if (_CHLHelpers.tileAt("fg",x,y+1) or 0)~=0 then return false end
        if not farmBodyClear(x+0.5,y+0.999,0.025) then return false end
        return touchGround(x-1,y) and touchGround(x+1,y)
    end
    local function touchStep(x,y)
        return touchGround(x,y) or touchGap(x,y) or touchFloorAnyway(x,y)
    end
    local function touchPathClear(fromX,toX,y,maxDistance)
        if math.abs(toX-fromX)>(maxDistance or 2) then return false end
        local step=toX>=fromX and 1 or -1
        for x=fromX,toX,step do
            if not touchGround(x,y) then return false end
        end
        return true
    end

    -- V81: Standalone native direct-navigation engine integrated with Auto Farm.
    -- Read the same persistent px/py table verified by the executor tests.
    -- No getgc, physics controller key simulation, or Jump/Fall during direct travel.
    function _CHLHelpers.nativeStatePhysics(stateFn,live,currentWorld)
        local read=(debug and debug.getupvalues) or getupvalues
        if type(read)~="function" or type(stateFn)~="function" or not live then return nil end
        local queue,seen={stateFn},{}
        local cursor=1
        while cursor<=#queue and cursor<=8 do
            local fn=queue[cursor];cursor+=1
            if not seen[fn] then
                seen[fn]=true
                local ok,roots=pcall(read,fn)
                if ok and type(roots)=="table" then
                    for _,root in pairs(roots) do
                        if type(root)=="table" and rawget(root,"world")==currentWorld then
                            local box=rawget(root,"boxHits")
                            if type(box)=="function" and type(rawget(root,"px"))=="number"
                                and type(rawget(root,"py"))=="number" and type(rawget(root,"vx"))=="number"
                                and type(rawget(root,"vy"))=="number" and type(rawget(root,"GRAV"))=="number"
                                and math.abs(root.px-live.x)<.2 and math.abs(root.py-live.y)<.2 then
                                return root,box
                            end
                            local inner=rawget(root,"state")
                            if type(inner)=="function" and not seen[inner] and #queue<8 then queue[#queue+1]=inner end
                        end
                    end
                end
            end
        end
    end
    local directPhysics,directBox=_CHLHelpers.nativeStatePhysics(refs.state,_CHLHelpers.getState(),world)
    if directPhysics then env.ChliseHubDirectPhysics=directPhysics end
    function rotation.faceTravel(dx)
        if directPhysics and math.abs(dx)>0.03 then
            directPhysics.facing=dx>0 and 1 or -1
        end
    end
    local directFlight=false
    local directOldGravity,directOldShort=nil,nil
    directRestore=function(keepHorizontal)
        if not directFlight or not directPhysics then return end
        directPhysics.GRAV=directOldGravity
        directPhysics.SHORT_JUMP_GRAV=directOldShort
        if not keepHorizontal then directPhysics.vx=0 end
        directPhysics.vy=0
        directFlight=false
        directOldGravity,directOldShort=nil,nil
    end
    local function directClear(x,y,avoid)
        if x<0.30 or x>world.w-0.30 or y<0.95 or y>world.h-0.02 then
            return false
        end
        -- v1.0.162: never fly THROUGH a saved/observed drop pile tile: the
        -- body touching it picks the whole stack back up (01:36 log: 200
        -- dropped, then 200 again on arrival home -> second trip).
        local reserved=env.ChliseHubReservedDropTiles
        if avoid and type(reserved)=="table" and next(reserved)~=nil and env.ChliseHubAvoidPiles~=false
            -- v1.0.163: going TO the drop stand may cross the pile (the only
            -- floor beside it can be behind it); only the way back avoids it.
            and not (rotation.enabled and (rotation.mode=="goBlock" or rotation.mode=="goSeed")) then
            for cx=math.floor(x-0.30),math.floor(x+0.30) do
                for cy=math.floor(y-0.90),math.floor(y-0.05) do
                    if reserved[cx..","..cy] then return false end
                end
            end
        end
        local ok,hit=pcall(directBox,x,y)
        if not ok then return false end
        if hit==false then return true end
        -- Native box checks may include a one-way platform surface.
        -- The segment check below decides whether its top is crossed downward.
        if not farmBodyClear(x,y,0.025) then return false end
        local platform=false
        for cy=math.floor(y-farmPhysics.H-0.025+0.001),math.floor(y+0.025) do
            for cx=math.floor(x-farmPhysics.HW-0.025),math.floor(x+farmPhysics.HW+0.025) do
                local id=_CHLHelpers.tileAt("fg",cx,cy)
                local item=id and db[id]
                if id==nil or (id~=0 and not item) then return false end
                if item and item.platform==true then platform=true end
            end
        end
        return platform
    end
    local function directSegment(ax,ay,bx,by,avoid)
        local dx,dy=bx-ax,by-ay
        if dy>0.0001 then
            -- A platform permits ascent and supports feet crossing from above.
            for row=math.ceil(ay-0.02),math.floor(by-0.02) do
                local t=math.clamp((row-ay)/dy,0,1)
                local x=ax+dx*t
                for col=math.floor(x-farmPhysics.HW-0.025),math.floor(x+farmPhysics.HW+0.025) do
                    local item=db[_CHLHelpers.tileAt("fg",col,row) or 0]
                    if item and item.platform==true then return false end
                end
            end
        end

        local d=math.sqrt(dx*dx+dy*dy)
        local n=math.max(1,math.ceil(d/0.22))
        for i=1,n do
            local t=i/n
            if not directClear(ax+dx*t,ay+dy*t,avoid) then return false end
        end
        return true
    end
    -- v1.0.164: pile avoidance is a PLANNING preference only: try a route
    -- around the pile first; if none exists, plan normally (no deadlock).
    local function directPathInner(sx,sy,tx,ty,avoid)
        if directSegment(sx,sy,tx,ty,avoid) then
            return {{x=tx,y=ty}}
        end
        local startX,startY=math.floor(sx),math.floor(sy-0.475)
        local endX,endY=math.floor(tx),math.floor(ty-0.475)
        local minX=math.max(0,math.min(startX,endX)-12)
        local maxX=math.min(world.w-1,math.max(startX,endX)+12)
        local minY=math.max(0,math.min(startY,endY)-12)
        local maxY=math.min(world.h-2,math.max(startY,endY)+12)
        local function id(x,y) return y*world.w+x end
        local start=id(startX,startY)
        local goal=id(endX,endY)
        local queue={{x=startX,y=startY}}
        local head=1
        local parent={[start]=false}
        local dirs={{1,0},{-1,0},{0,-1},{0,1}}
        local count=0
        while head<=#queue and count<1800 do
            local node=queue[head];head+=1;count+=1
            local index=id(node.x,node.y)
            if index==goal then
                local raw={}
                while index~=start do
                    local x=index%world.w
                    local y=math.floor(index/world.w)
                    table.insert(raw,1,{x=x+0.5,y=y+0.999})
                    index=parent[index]
                    if index==nil then return nil end
                end
                local optimized={}
                local px,py=sx,sy
                local i=1
                while i<=#raw do
                    local best=nil
                    for j=#raw,i,-1 do
                        if directSegment(px,py,raw[j].x,raw[j].y,avoid) then
                            best=j;break
                        end
                    end
                    if not best then return nil end
                    optimized[#optimized+1]=raw[best]
                    px,py=raw[best].x,raw[best].y
                    i=best+1
                end
                return optimized
            end
            for _,dir in ipairs(dirs) do
                local nx,ny=node.x+dir[1],node.y+dir[2]
                if nx>=minX and nx<=maxX and ny>=minY and ny<=maxY then
                    local ni=id(nx,ny)
                    if parent[ni]==nil then
                        local cx,cy=node.x+0.5,node.y+0.999
                        local ex,ey=nx+0.5,ny+0.999
                        if directSegment(cx,cy,ex,ey,avoid) then
                            parent[ni]=index
                            queue[#queue+1]={x=nx,y=ny}
                        end
                    end
                end
            end
            if count%100==0 then task.wait() end
        end
        return nil
    end
    local function directPath(sx,sy,tx,ty)
        for _,avoid in ipairs({true,false}) do
            local path=directPathInner(sx,sy,tx,ty,avoid)
            if path then return path end
            -- A partly supported body must leave the platform lip before descending.
            local cx,cy=math.floor(sx)+0.5,math.floor(sy-0.475)+0.999
            if (math.abs(cx-sx)>0.001 or math.abs(cy-sy)>0.001)
                and directSegment(sx,sy,cx,cy,avoid) then
                local centered=directPathInner(cx,cy,tx,ty,avoid)
                if centered and #centered>0 then
                    table.insert(centered,1,{x=cx,y=cy})
                    return centered
                end
            end
        end
        return nil
    end
    local directSpeed=_CHLHelpers.airRobinsonSpeed(db[496]) -- Native Air Robinsons: 7.2 x 1.33.
    local function directMoveTo(tx,ty,run,limit,harvest,goalNeeded,keepTravel,axis)
        if not directPhysics or not directBox or not touchLive(run) then return false end
        local p=directPhysics
        if not directClear(tx,ty) then return false end
        if axis=="x" then ty=p.py;p.vy=0
        elseif axis=="y" then tx=p.px;p.vx=0 end
        local path
        if axis then
            if not directSegment(p.px,p.py,tx,ty) then return false end
            path={{x=tx,y=ty}}
        else
            path=directPath(p.px,p.py,tx,ty)
        end
        if not path then return false end
        if not directFlight then
            touchRelease()
            directOldGravity,directOldShort=p.GRAV,p.SHORT_JUMP_GRAV
            p.GRAV=0;p.SHORT_JUMP_GRAV=0
            p.vx=0;p.vy=0
            directFlight=true
        end
        local started=os.clock()
        local last=started
        local waypoint=1
        local speed=tonumber(env.ChliseHubDirectSpeed) or directSpeed
        speed=math.clamp(speed,2,directSpeed)
        local routeLength=0
        local lastX,lastY=p.px,p.py
        for _,node in ipairs(path) do
            local dx,dy=node.x-lastX,node.y-lastY
            routeLength+=math.sqrt(dx*dx+dy*dy)
            lastX,lastY=node.x,node.y
        end
        local timeout=math.max(limit or 0,routeLength/speed+3)
        local arrived=false
        local lastProgress=started
        local best=math.huge
        local lastAction=0
        local velLastDt=nil
        local fallRecoveries=0
        while touchLive(run) and os.clock()-started<timeout do
            -- Native place/punch calls are serviced while Direct Nav moves.
            -- No new world-wide scan occurs inside this movement loop.
            local actionNow=os.clock()
            -- v1.0.109: NO plant/harvest while Direct Nav is flying
            -- (gravity 0): those placements came back UNCONFIRMED. Work
            -- starts only after Direct is off and the avatar has landed.
            if env.ChliseHubDirectWork==true
                and moveFarmAction and (phase=="plant" or phase=="harvest")
                and not (rotation.enabled and rotation.mode~="farm")
                and env.ChliseHubDirectTestRun==nil
                and actionNow-lastAction>=0.08 then
                lastAction=actionNow
                local ok,err=pcall(moveFarmAction,run,true)
                if not ok and actionNow-phaseActionLast>5 then
                    phaseActionLast=actionNow
                    warn("[DIRECT WORK] Native action:",err)
                end
            end
            -- A native Plant/Harvest action can complete the goal BEFORE
            -- Direct Navigation reaches its old destination. Replan from
            -- the actual current position instead of walking there and back.
            if goalNeeded and not goalNeeded() then
                arrived=true
                break
            end
            if phase=="harvest" and not rotation.farmDropping
                and (not rotation.enabled or rotation.mode=="farm")
                and rotation.harvestFull() then
                tractor.unequip("200 capacity Direct Nav")
                break
            end
            local now=os.clock()
            local dt=math.min(0.05,now-last)
            last=now
            p.GRAV=0;p.SHORT_JUMP_GRAV=0
            if axis or env.ChliseHubVelocityNav~=false then
                -- premium.9 VELOCITY NAV (VelTest 00:01-00:04: vx never reset
                -- by the game, 0.00 overshoot). Drive vx/vy along the route;
                -- the game's own physics moves + collides. Constant speed;
                -- the LAST step uses remain/dt so it lands exactly, no snap.
                local reach=speed*math.max(1/120,velLastDt or 1/60)*0.9
                while waypoint<=#path do
                    local node=path[waypoint]
                    local dx,dy=node.x-p.px,node.y-p.py
                    local d=math.sqrt(dx*dx+dy*dy)
                    -- intermediate corners: switch to the next node once this
                    -- frame would reach it (no stop-and-go at every tile)
                    local nextNode=path[waypoint+1]
                    local canContinue=nextNode and directSegment(p.px,p.py,nextNode.x,nextNode.y)
                    -- Reach the platform top before restoring gravity; proximity below it is not a landing.
                    local feetClear=nextNode~=nil or p.py<=node.y+0.0005
                    if (d<0.05 and feetClear and (not nextNode or canContinue))
                        or (nextNode and d<reach and canContinue) then
                        waypoint+=1;best=math.huge;lastProgress=now
                    else break end
                end
                if waypoint>#path then
                    if not keepTravel then p.vx=0;p.vy=0 end
                    arrived=true;break
                end
                local node=path[waypoint]
                local dx,dy=node.x-p.px,node.y-p.py
                local remain=math.sqrt(dx*dx+dy*dy)
                -- Finish the corner before testing the outgoing segment. At
                -- 0.001..0.005 tiles short, a diagonal still clips the wall.
                -- Do not abandon a valid route before velocity reaches it.
                if remain<0.000001 then
                    if path[waypoint+1] and directSegment(node.x,node.y,
                        path[waypoint+1].x,path[waypoint+1].y) then
                        waypoint+=1;best=math.huge;lastProgress=now
                        p.vx=0;p.vy=0
                        continue
                    end
                    break
                end
                local frameDt=math.max(1/120,velLastDt or 1/60)
                local v=speed
                if remain<speed*frameDt then
                    v=remain/frameDt
                end
                p.vx=axis=="y" and 0 or dx/remain*v
                p.vy=axis=="x" and 0 or dy/remain*v
                rotation.faceTravel(p.vx)
                if now-(env.ChliseHubTravelLogAt or 0)>=3 then
                    env.ChliseHubTravelLogAt=now
                    print(string.format("[LOCAL VEL TRAVEL] %s | X%.2f Y%.2f -> %.2f %.2f | vx %.2f vy %.2f | waypoint %d/%d",
                        tostring(phase),p.px,p.py,tx,ty,p.vx,p.vy,waypoint,#path))
                end
                if remain<best-0.02 then best=remain;lastProgress=now end
                if now-lastProgress>1.4 then
                    -- A stalled vertical descent may resume under native gravity; never force it through a surface.
                    if dy>0.15 and math.abs(dx)<0.35 and fallRecoveries<2
                        and directSegment(p.px,p.py,p.px,math.min(node.y,p.py+0.45)) then
                        fallRecoveries+=1
                        local fallY=p.py
                        directRestore()
                        touchRelease()
                        local fallAt=os.clock()
                        while touchLive(run) and os.clock()-fallAt<0.8 do
                            if p.py>fallY+0.12 then break end
                            task.wait(0.03)
                        end
                        local fresh=touchLive(run) and p.py>fallY+0.12 and directPath(p.px,p.py,tx,ty)
                        if fresh and #fresh>0 then
                            directOldGravity,directOldShort=p.GRAV,p.SHORT_JUMP_GRAV
                            p.GRAV=0;p.SHORT_JUMP_GRAV=0;p.vx=0;p.vy=0
                            directFlight=true
                            path=fresh;waypoint=1;best=math.huge
                            lastProgress=os.clock();last=lastProgress;velLastDt=nil
                            timeout+=0.8
                            print("[LOCAL FALL RECOVERY]",fallRecoveries,"| from",fallY,"to",p.py,"| replanned",#path)
                            continue
                        end
                    end
                    print("[LOCAL NAV STALL] target",tx,ty,"waypoint",waypoint,"at",p.px,p.py,"remain",remain,"| vy",p.vy,"gravity",p.GRAV)
                    break
                end
                velLastDt=game:GetService("RunService").Heartbeat:Wait()
                continue
            end
            local budget=speed*dt
            local transitions=0
            while budget>0.00001 and waypoint<=#path and transitions<12 do
                local node=path[waypoint]
                local dx,dy=node.x-p.px,node.y-p.py
                local remaining=math.sqrt(dx*dx+dy*dy)
                if remaining<0.035 then
                    p.px=node.x;p.py=node.y
                    waypoint+=1;transitions+=1
                else
                    local step=math.min(budget,remaining)
                    local nx=p.px+dx/remaining*step
                    local ny=p.py+dy/remaining*step
                    if not directSegment(p.px,p.py,nx,ny) then
                        budget=0
                        waypoint=-1
                        break
                    end
                    rotation.faceTravel(dx)
                    p.px=nx;p.py=ny
                    p.vx=0;p.vy=0
                    budget-=step
                    if step>=remaining-0.00001 then
                        waypoint+=1;transitions+=1
                    else break end
                end
            end
            if waypoint==-1 then break end
            p.vx=0;p.vy=0
            if waypoint>#path then arrived=true;break end
            local current=path[waypoint]
            local dx,dy=current.x-p.px,current.y-p.py
            local remain=math.sqrt(dx*dx+dy*dy)
            if remain<best-0.02 then best=remain;lastProgress=now end
            if now-lastProgress>1.4 then break end
            game:GetService("RunService").Heartbeat:Wait()
        end
        if not arrived or not keepTravel then directRestore() end
        return arrived
    end
    if directPhysics then
        print("[AUTO FARM DIRECT NAV] Enabled | Air Robinsons speed",directSpeed,"| Collision-aware")
    else
        warn("[AUTO FARM DIRECT NAV] Native state unavailable; legacy movement retained")
    end
    local function touchMoveToInner(targetX,row,run,limit)
        -- Native input is required during harvest/collect for actual contact
        -- and server processing; direct position writes alone do not confirm it.
        local t0=os.clock()
        local previous,lastProgress=nil,t0
        local settleSince=nil
        local airUntil,jumpUntil=0,0
        local velTouchDt=nil
        while touchLive(run) and os.clock()-t0<(limit or 1.6) do
            local state,_,py=touchPosition()
            if not state then break end
            local hopping=os.clock()<airUntil
            if py~=row or state.grounded==false then
                if not hopping then break end
                -- mid-hop over a gap: keep heading to the far side
                local hd=targetX>state.x and 1 or -1
                touchInput.left=hd<0;touchInput.right=hd>0
                touchInput.jump=os.clock()<jumpUntil
                task.wait(0.03)
                continue
            end
            if touchInput.jump and os.clock()>=jumpUntil then touchInput.jump=false end
            local lh=hopFails.last
            if lh and (state.x-(lh.x+0.5))*lh.dir>0.5 then
                hopFails[lh.k]=0 -- landed on the far side: hop works here
                hopFails.last=nil
            end
            -- gap right ahead in the travel direction: jump now
            do
                local hd=targetX>state.x and 1 or -1
                local ahead=math.floor(state.x+hd*0.55)
                -- 1-tile holes are crossed by WALKING at full speed (the
                -- body spans 0.6 tile; the fall during the crossing is tiny).
                -- The hop hit the ceiling at X98 Y34; opt-in only.
                if env.ChliseHubGapHop==true
                    and math.abs(targetX-state.x)>0.6 and ahead~=math.floor(state.x)
                    and touchGap(ahead,row) and not hopping then
                    touchInput.jump=true
                    jumpUntil=os.clock()+0.16
                    airUntil=os.clock()+1.1
                    lastProgress=os.clock()
                    local k=row*world.w+ahead
                    hopFails[k]=(hopFails[k] or 0)+1
                    hopFails.last={k=k,x=ahead,dir=hd}
                    print("[AUTO FARM GAP HOP] row",row,"| gap X",ahead,"| dir",hd>0 and "RIGHT" or "LEFT",
                        "| try",hopFails[k])
                end
            end
            -- Rotation FULL 200 has priority even while a long harvest
            -- corridor is active: return control to rotationStep immediately.
            if phase=="harvest" and not rotation.farmDropping
                and (not rotation.enabled or rotation.mode=="farm")
                and rotation.harvestFull() then
                touchRelease()
                tractor.unequip("full 200 before Break")
                print("[FARM] CAPACITY INTERRUPT HARVEST | block or seed reached 200")
                -- this row's end-of-row collect sweep did not run
                harvestSweep.pendingRow=row
                return false
            end
            -- Keep the SAME movement input active while placing seeds or
            -- punching mature trees. Calls never yield inside the action hook.
            if moveFarmAction and (phase=="plant" or phase=="harvest")
                and state.grounded~=false then
                local ok,err=pcall(moveFarmAction,run,true)
                if not ok and os.clock()-phaseActionLast>5 then
                    phaseActionLast=os.clock()
                    warn("[AUTO FARM CONTINUOUS] Action hook:",err)
                end
            end
            local production=env.ChliseHubDirtProduction
            if production and phase=="harvest" and _CHLHelpers.countItem(production.material)>=(production.cycle and production.cycle.mode=="seed" and 200 or production.goal) then
                touchRelease();return false
            end
            if production and phase=="plant" and production.cycle
                and not plantPending and (production.cycle.remaining<=0
                    or _CHLHelpers.countItem(seedId)<=(production.reserveSeed or 0)) then
                touchRelease();return false
            end
            -- Continuous Plant is rate-limited by native placement.
            -- A 24-tile walk must NEVER outrun the next unplanted seed.
            if phase=="plant" and seedId and _CHLHelpers.countItem(seedId)<=0
                and not plantPending then
                touchRelease()
                return false -- all seeds were consumed mid-corridor
            end
            if phase=="harvest" and ((harvestSweep.active and harvestSweep.row==row)
                or (orderedHarvestGoal and orderedHarvestGoal.y==row)) then
                adjustHarvestSpeedNearTree(state,row)
            end
            local steerX=targetX
            local waitingForPlant=false
            -- Harvest is a committed row sweep. Do NOT brake, reverse,
            -- or compare against a locked crop during the walk.
            local waitingForHarvest=false
            if phase=="plant" and plantOn and seedId
                and plantSweep.row==row and _CHLHelpers.countItem(seedId)>0 then
                local pendingX=plantPending and plantPending.x or plantSweep.cursor
                local direction=plantSweep.dir
                if type(pendingX)=="number" and
                    (targetX-state.x)*direction>0 then
                    local cap=pendingX+0.5+direction*(tonumber(env.ChliseHubPlantLead) or 100)
                    steerX=direction>0 and math.min(steerX,cap)
                        or math.max(steerX,cap)
                    waitingForPlant=steerX~=targetX
                end
            end
            local dx=steerX-state.x
            local vx=state.vx or 0
            -- Stop inside tile center using current speed + native deceleration.
            -- Never report arrival while still sliding at 2 tiles/sec.
            local finalDx=targetX-state.x
            local decel=math.max(1,farmPhysics.DECEL or 48)
            local predictedStop=state.x+vx*math.abs(vx)/(2*decel)
            local residual=steerX-predictedStop
            local atCenter=math.abs(finalDx)<=0.11 and math.abs(vx)<=0.45
            if atCenter then
                touchInput.left=false
                touchInput.right=false
                settleSince=settleSince or os.clock()
                if os.clock()-settleSince>=0.055 then
                    touchRelease()
                    return true
                end
            else
                settleSince=nil
            end
            local dir=0
            if not atCenter then
                if math.abs(residual)>0.12 then
                    dir=residual>0 and 1 or -1
                elseif math.abs(vx)>0.55 then
                    -- Counter-steer to stop BEFORE the center, not after it.
                    dir=vx>0 and -1 or 1
                elseif math.abs(dx)>0.16 then
                    dir=dx>0 and 1 or -1
                end
                if waitingForPlant and plantSweep.dir*dx<0 then
                    dir=0 -- never reverse between consecutive planting tiles
                end
            end
            -- Native SPEED is reduced continuously for Harvest only.
            -- No duty-cycle stop/go, so punching remains a smooth row sweep.
            if (phase=="plant" or phase=="harvest" or phase=="collect" or env.ChliseHubVelocityTouch~=false) and directPhysics then
                -- premium.10 VELOCITY TOUCH (opt-in): no key input; set vx
                -- toward steerX at native walk speed, gravity ON (stays on
                -- the floor), last step = remaining/dt so it stops on center.
                touchInput.left=false;touchInput.right=false
                local walk=tonumber(env.ChliseHubVelocityTouchSpeed)
                    or (nativeHarvestSpeedTable and tonumber(nativeHarvestSpeedTable.SPEED))
                    or 4.5
                local frameDt=math.max(1/120,velTouchDt or 1/60)
                local want=steerX-state.x
                local v=0
                -- premium.13: harvest slows by the ACTUAL travel direction
                -- (harvestSweep.dir can be stale after a resume sweep, so the
                -- row-end trees at X0..3 were passed at full 7.2 speed).
                if phase=="harvest" and seedId and harvestSweep.active
                    and harvestSweep.row==row and math.floor(state.y-0.475)==row
                    and math.abs(want)>0.03 then
                    local mdir=want>0 and 1 or -1
                    local cx=math.floor(state.x)
                    for k=0,3 do
                        local x=cx+k*mdir
                        local ahead=((x+0.5)-state.x)*mdir
                        if x>=0 and x<world.w and ahead>=-0.05 and ahead<=2.2
                            and _CHLHelpers.tileAt("fg",x,row)==seedId and readyTree(x,row) then
                            walk=math.min(walk,tonumber(env.ChliseHubVelHarvestSlow) or 2.5)
                            break
                        end
                    end
                end
                if phase=="plant" and plantOn and seedId and plantSweep.row==row
                    and _CHLHelpers.countItem(seedId)>0 then
                    -- Slow only near the spot actually being planted next,
                    -- not every empty tile passed on the way to the sweep start.
                    local nt=rotation.nearestPlant
                    local near=type(nt)=="table" and nt.y==row
                        and math.abs((nt.x+0.5)-state.x)<=(tonumber(env.ChliseHubPlantSlowRange) or 1.5)
                    if near then
                        walk=math.min(walk,tonumber(env.ChliseHubVelPlantSpeed) or 4.5)
                    else
                        walk=math.min(walk,tonumber(env.ChliseHubVelPlantFast) or walk)
                    end
                end
                if not atCenter and not (waitingForPlant and plantSweep.dir*want<0)
                    and math.abs(want)>0.03 then
                    local approach=math.abs(want)/frameDt
                    if phase=="plant" and waitingForPlant then
                        approach=math.abs(want)*(tonumber(env.ChliseHubPlantEase) or 3)
                    end
                    v=math.sign(want)*math.min(walk,approach)
                end
                directPhysics.vx=v
                rotation.faceTravel(v)
                if os.clock()-(env.ChliseHubVelLogAt or 0)>3 then
                    env.ChliseHubVelLogAt=os.clock()
                    print(string.format("[VEL] touch %s | row Y%d | X%.1f -> %.1f | vx %.1f",
                        tostring(phase),row,state.x,steerX,v))
                end
            else
                touchInput.left=dir<0;touchInput.right=dir>0
            end
            if previous==nil or math.abs(previous-state.x)>0.07 then
                previous=state.x;lastProgress=os.clock()
            end
            if waitingForPlant and (plantPending or math.abs(dx)<0.9) then
                lastProgress=os.clock() -- expected wait for next native action
            end
             if os.clock()-lastProgress>0.9 then break end
            velTouchDt=task.wait(0.04)
        end
        touchRelease()
        return false
    end
    local function touchMoveTo(targetX,row,run,limit,travelOnly)
        if not travelOnly and (not rotation.enabled or rotation.mode=="farm") then
            return touchMoveToInner(targetX,row,run,limit)
        end
        local previousPhase=phase
        phase="travel"
        restoreHarvestSpeed()
        local ok,moved=pcall(touchMoveToInner,targetX,row,run,limit)
        phase=previousPhase
        if not ok then error(moved,0) end
        return moved
    end
    local function touchDropPresent(drop)
        local fn=rawget(world,"dropList")
        if type(fn)~="function" then return false end
        local ok,list=pcall(fn)
        if not ok or type(list)~="table" then return false end
        for _,d in pairs(list) do
        if _CHLHelpers.isHiddenCollectDrop(d) then continue end
            if type(d)=="table" and d.uid==drop.uid
                and (tonumber(d.n) or 0)>0 then return true end
        end
        return false
    end
    -- Never collect a saved Auto Drop pile as ordinary Farm loot.
    -- Prior versions protected only the SEED point, allowing the Farm
    -- collector to re-take dropped BLOCK stacks and trigger 200/200 again.
    -- Explicit seedStashDrop() refill bypasses this ordinary collect guard.
    local function reservedAutoDropPile(d)
        if type(d)~="table" or type(d.id)~="number"
            or type(d.x)~="number" or type(d.y)~="number"
            or d.id==112 then return false end
        local item=db[d.id]
        if type(item)~="table" then return false end
        local kind=item.kind=="seed" and "seed" or
            (cropBlockId() and d.id==cropBlockId() and "block" or nil)
        if not kind then return false end
        local cfg=rotation.dropConfig()
        if type(cfg)~="table" or cfg.world~=refs.worldKey()
            or type(cfg.points)~="table" then return false end
        -- Only the pile itself is protected: the exact saved Seed/Block drop
        -- tile, plus landing tiles Rotation observed after a drop. The old
        -- 2.5-tile radius also hid normal harvest loot next to the point.
        local tx,ty=math.floor(d.x),math.floor(d.y)
        local reserved=env.ChliseHubReservedDropTiles
        if type(reserved)=="table" and reserved[tx..","..ty] then return true end
        for _,name in ipairs({"seed","block","block2"}) do
            local point=cfg.points[name]
            if type(point)=="table" then
                local x,y=point.dropX or point.x,point.dropY or point.y
                if type(x)=="number" and type(y)=="number"
                    and tx==math.floor(x) and ty==math.floor(y) then
                    return true
                end
            end
        end
        return false
    end
    local function touchFind()
        if os.clock()<(env.ChliseHubNoCollectUntil or 0) then return nil end
        local state,x,y=touchPosition()
        if not state or not state.grounded then return nil end
        local target=rotation.nearestTarget("drop")
        if not target then return nil end
        local dx,dy=math.floor(target.x),math.floor(target.y)
        if math.abs(dx-x)<=2 and (dy==y or dy==y-1)
            and touchPathClear(x,dx,y) then return target,x,y end
        return nil
    end
    local function touchOne(run,forcedDrop)
        local target,hx,hy
        if forcedDrop then
            local state,x,y=touchPosition()
            if not state or not state.grounded then return false end
            target,hx,hy=forcedDrop,x,y
            local dx,dy=math.floor(target.x),math.floor(target.y)
            if math.abs(dx-hx)>2 or
                (dy~=hy and dy~=hy-1) or
                not touchPathClear(hx,dx,hy) then
                return false
            end
        else
            target,hx,hy=touchFind()
        end
        if not target then return false end
        -- Avoid taking over movement if another feature controls it.
        local ok,reason=touchHook()
        if not ok then
            if os.clock()-touchLast>5 then
                touchLast=os.clock()
                print("[AUTO FARM TOUCH] Waiting:",reason)
            end
            return false
        end
        local uid=target.uid
        local item=target.id and db[target.id]
        local kind=target.id==112 and "gems"
            or (item and item.kind=="seed" and "seed" or "block")
        local before=target.id and target.id~=112 and _CHLHelpers.countItem(target.id) or nil
        local reached=false
        local tx=math.floor(target.x)
        local above=math.floor(target.y)==hy-1
        -- Sweep THROUGH a same-row drop rather than braking at its center.
        -- Native pickup triggers on proximity. Only chase a missed drop on
        -- a later pass if its UID is still present in the world.
        local state=touchPosition()
        local direction=state and (tx+0.5>=state.x and 1 or -1) or preferredDir
        local passX=tx+0.5
        if not above and tx>0 and tx<world.w-1
            and touchGround(tx+direction,hy) then
            passX=tx+0.5+direction*0.85
        elseif tx==0 or tx==world.w-1 then
            -- The farthest world tile has no floor beyond its boundary.
            -- Approach actual drop position from inside, never x<0 / x>=w.
            passX=math.clamp(target.x,tx+0.36,tx+0.64)
        end
        if touchLive(run) and touchDropPresent(target) then
            reached=touchMoveTo(passX,hy,run,
                math.min(3.3,1.6+math.abs(passX-(state and state.x or passX))*0.35))
        end
        touchRelease()
        if touchLive(run) and not above
            and (tx==0 or tx==world.w-1)
            and touchDropPresent(target) then
            -- Boundary mop-up: a normal sweep can stop at tile center
            -- before the outermost drop actually touches the player.
            local edgeX=tx==0 and 0.34 or world.w-0.34
            local edgeState,ex,ey=touchPosition()
            if edgeState and edgeState.grounded and ey==hy
                and touchGround(tx,hy) then
                touchMoveTo(edgeX,hy,run,1.8)
                local edgeDir=tx==0 and -1 or 1
                local hold=os.clock()
                while touchLive(run) and touchDropPresent(target)
                    and os.clock()-hold<0.65 do
                    touchInput.left=edgeDir<0
                    touchInput.right=edgeDir>0
                    task.wait(0.04)
                end
                touchRelease()
                print("[AUTO FARM EDGE DROP]",uid,
                    "tile",tx,hy,"still",touchDropPresent(target))
            end
        end
        if reached and touchLive(run) then
            if above then
                -- Zekio-style small jump: touch a drop floating one row up.
                touchInput.jump=true
                local t0=os.clock()
                local airborne=false
                while touchLive(run) and os.clock()-t0<1.35 do
                    local state=touchPosition()
                    if not state then break end
                    if state.grounded==false then
                        airborne=true
                        touchInput.jump=false
                    end
                    if airborne and state.grounded then break end
                    if not airborne and os.clock()-t0>0.4 then break end
                    task.wait(0.04)
                end
                touchRelease()
            end
        end
        local disappeared=not touchDropPresent(target)
        if disappeared then
            touchCount+=1
            local after=target.id and target.id~=112 and _CHLHelpers.countItem(target.id) or nil
            print("[AUTO FARM TOUCH]",kind,"UID removed:",uid,
                "| item",target.id,"| bag",before or "-", "->",after or "-")
        end
        -- Do not return home after every touch; continue the collect sweep
        -- from the last drop. The old return-to-home caused back-and-forth.
        if ownRun==run then touchUnhook() end
        -- A leftover UID is revisited, not pursued while standing still.
        -- Keep a short cooldown so subsequent drops can be swept first.
        touchCooldown[uid]=os.clock()+(disappeared and 0.4 or 1.6)
        if not disappeared then
            print("[AUTO FARM TOUCH MISSED] UID",uid,
                "| still in native dropList; revisit on next pass")
        end
        return disappeared
    end

    local switching=false
    alive=function()
        local production=env.ChliseHubDirtProduction
        return env.ChliseHubFarmGeneration==gen
            and (active or (production and production.generation==gen and production.live())
                or (env.ChliseHubBuilderTravel and env.ChliseHubBuilderTravel.generation==gen
                    and env.ChliseHubBuilderTravel.live()))
    end
    local function status(t)
        local now=os.clock()
        -- Routine per-tile updates were rebuilding WindUI continuously.
        -- Keep transition/warning messages immediately visible.
        local routine=(rotation.enabled or env.ChliseHubDirtProduction~=nil) and
            (t:find("Plant moving",1,true)==1
             or t:find("Harvest moving",1,true)==1
             or t:find("Phase plant |",1,true)==1)
        if routine then
            if now-lastRotationLogAt>=2 then
                print("[AUTO FARM]",t)
                lastRotationLogAt=now
            end
        elseif t~=lastStatus or now-lastStatusAt>8 then
            print("[AUTO FARM]",t)
        end
        lastStatus,lastStatusAt=t,now
        if statusUI and now-lastUIStatusAt>=(routine and 3 or 1.2) then
            lastUIStatusAt=now
            pcall(function()
                statusUI:SetDesc(t.." | Plant "..planted.." | Harvest "..harvested
                    .." | Touch "..touchCount)
            end)
        end
    end
    local function checkTreeTable(t,nonempty)
        if type(t)~="table" or t==world or rawget(t,"fg")~=nil
            or getmetatable(t)~=nil then return false end
        if nonempty and next(t)==nil then return false end
        local n=0
        for idx,e in pairs(t) do
            n+=1
            if n>10 then break end
            if type(idx)~="number" or idx<0 or idx>=world.w*world.h
                or type(e)~="table" or type(rawget(e,"p"))~="number" then
                return false
            end
        end
        return true
    end
    -- Zekio-style tree map discovery: the native table is sometimes hidden
    -- inside remote/render callbacks instead of World.tileChanged.
    local function treeShape(t)
        if type(t)~="table" or t==world or rawget(t,"fg")~=nil
            or getmetatable(t)~=nil then return nil end
        local W,H=world.w,world.h
        local now=workspace:GetServerTimeNow()
        local good,bad,mode,field=0,0,nil,nil
        local checked=0
        for k,v in pairs(t) do
            checked+=1
            if checked>12 then break end
            local x,y,e,m=nil,nil,nil,nil
            if type(k)=="number" and k%1==0 and k>=0 then
                if type(v)=="table" and k<H and
                    type(rawget(v,"p"))~="number" then
                    local cx,ce=next(v)
                    if type(cx)=="number" and cx>=0 and cx<W then
                        x,y,e,m=cx,k,ce,"rows"
                    end
                elseif k<W*H then
                    x,y,e,m=k%W,math.floor(k/W),v,"idx"
                end
            elseif type(k)=="string" then
                local cx,cy=k:match("^(%d+),(%d+)$")
                if cx then x,y,e,m=tonumber(cx),tonumber(cy),v,"xy" end
            end
            if not x or not y or x>=W or y>=H
                or (mode and mode~=m) then return nil end
            mode=m
            local stamp,key=nil,nil
            if type(e)=="number" then stamp,key=e,"p"
            elseif type(e)=="table" then
                stamp,key=rawget(e,"p"),"p"
                if type(stamp)~="number" then
                    for fk,fv in pairs(e) do
                        if type(fv)=="number" and math.abs(fv-now)<86400*90 then
                            stamp,key=fv,fk
                            break
                        end
                    end
                end
            end
            local id=_CHLHelpers.tileAt("fg",x,y)
            local item=id and db[id]
            if type(stamp)=="number" and math.abs(stamp-now)<86400*90
                and item and item.kind=="seed" then
                good+=1
                field=key
            else bad+=1 end
        end
        if good==0 or bad>good then return nil end
        return mode,field or "p"
    end
    local function findTreesDeep()
        local queue,seenF,seenT={}, {}, {}
        local function addFn(fn)
            if type(fn)=="function" and not seenF[fn] then
                queue[#queue+1]=fn
            end
        end
        local function accept(t)
            if type(t)~="table" or seenT[t] then return false end
            seenT[t]=true
            local mode,key=treeShape(t)
            if mode then
                treeData,treeWorld=t,world
                treeMode,treeStampKey=mode,key
                print("[AUTO FARM TREE] Found",mode,"timestamp",key)
                return true
            end
            return false
        end
        for _,v in pairs(world) do
            if type(v)=="table" and accept(v) then return true end
            if type(v)=="function" then addFn(v) end
        end
        if type(getconnections)=="function" then
            local rs=game:GetService("ReplicatedStorage")
            local remotes=rs:FindFirstChild("WorldRemotes")
            if remotes then
                for _,ev in ipairs(remotes:GetChildren()) do
                    if ev:IsA("RemoteEvent") then
                        local ok,list=pcall(getconnections,ev.OnClientEvent)
                        if ok and type(list)=="table" then
                            for _,conn in ipairs(list) do
                                local okFn,fn=pcall(function() return conn.Function end)
                                if okFn then addFn(fn) end
                            end
                        end
                    end
                end
            end
            for _,name in ipairs({"RenderStepped","Heartbeat","Stepped"}) do
                local ok,sig=pcall(function() return RunService[name] end)
                if ok and sig then
                    local good,list=pcall(getconnections,sig)
                    if good and type(list)=="table" then
                        for _,conn in ipairs(list) do
                            local okFn,fn=pcall(function() return conn.Function end)
                            if okFn then addFn(fn) end
                        end
                    end
                end
            end
        end
        local i,visited=1,0
        while i<=#queue and visited<1100 do
            local fn=queue[i]
            i+=1
            if not seenF[fn] then
                seenF[fn]=true
                visited+=1
                for _,v in ipairs(_CHLHelpers.getUpvaluesSafe(fn)) do
                    if type(v)=="table" then
                        if accept(v) then return true end
                    elseif type(v)=="function" then addFn(v) end
                end
                if visited%100==0 then task.wait() end
            end
        end
        -- Some builds expose native tree tables via getgc rather than the
        -- direct World/Render callbacks. Search bounded, validate by live seed.
        local inspected=0
        if type(getgc)=="function" then
            local ok,objects=pcall(getgc,true)
            if ok and type(objects)=="table" then
                for _,obj in pairs(objects) do
                    inspected+=1
                    if type(obj)=="table" and accept(obj) then
                        print("[AUTO FARM TREE] getgc table found at",inspected)
                        return true
                    end
                    if inspected%1400==0 then task.wait() end
                    if inspected>=10000 then break end
                end
            end
        end
        print("[AUTO FARM TREE] No map | callbacks",visited,
            "| getgc objects",inspected)
        return false
    end
    local function findTrees()
        _CHLHelpers.hitchMark("findTrees")
        if treeData and treeWorld==world then return true end
        -- v1.0.30: native tree map lives in the shared state captured
        -- by world.treeLook. Find it directly before costly GC scanning.
        local look=rawget(world,"treeLook")
        if type(look)=="function" then
            for _,state in ipairs(_CHLHelpers.getUpvaluesSafe(look)) do
                if type(state)=="table" then
                    local nativeTrees=rawget(state,"trees")
                    if checkTreeTable(nativeTrees,true) then
                        treeData,treeWorld=nativeTrees,world
                        treeMode,treeStampKey="idx","p"
                        print("[AUTO FARM TREE] Native treeLook state | idx timestamp p")
                        return true
                    end
                end
            end
        end
        if os.clock()<scanAfter then return false end
        scanAfter=os.clock()+9
        treeData=nil
        treeWorld=world
        for _,name in ipairs({"tileChanged","treeChanged","setTree"}) do
            local fn=rawget(world,name)
            if type(fn)=="function" then
                local ups=_CHLHelpers.getUpvaluesSafe(fn)
                local roots={}
                for _,v in ipairs(ups) do
                    if type(v)=="table" and v~=world then roots[v]=true end
                end
                for _,g in ipairs(ups) do
                    if type(g)=="function" then
                        local hasW,nt,shared=false,0,{}
                        for _,v in ipairs(_CHLHelpers.getUpvaluesSafe(g)) do
                            if rawequal(v,world) then hasW=true
                            elseif type(v)=="table" then
                                nt+=1
                                if roots[v] then shared[#shared+1]=v end
                            end
                        end
                        if hasW and nt<=3 and #shared==1
                            and checkTreeTable(shared[1],false) then
                            treeData,treeWorld=shared[1],world
                            treeMode,treeStampKey="idx","p"
                            print("[AUTO FARM TREE] Linked structural table")
                            return true
                        end
                    end
                end
                for t in pairs(roots) do
                    local m,key=treeShape(t)
                    if m then
                        treeData,treeWorld=t,world
                        treeMode,treeStampKey=m,key
                        print("[AUTO FARM TREE] Linked direct",m,key)
                        return true
                    end
                end
            end
        end
        return findTreesDeep()
    end
    -- One crop per Farm cycle. Existing trees and newly planted trees use
    -- the SAME selected seed ID and readiness evaluation.
    local function treeStatus(x,y)
        if not seedId then return "no-selection" end
        local id=_CHLHelpers.tileAt("fg",x,y)
        if id~=seedId then return "other-seed" end
        local item=id and db[id]
        if type(item)~="table" or item.kind~="seed" then
            return "invalid-seed"
        end
        local plantedAt=nil
        if treeData and treeWorld==world then
            local e
            if treeMode=="xy" then
                e=treeData[tostring(x)..","..tostring(y)]
            elseif treeMode=="rows" then
                local row=treeData[y]
                e=type(row)=="table" and row[x] or nil
            else
                e=treeData[y*world.w+x]
            end
            if type(e)=="number" then plantedAt=e
            elseif type(e)=="table" then
                plantedAt=tonumber(e[treeStampKey] or e.p)
            end
        end
        if type(plantedAt)~="number" then
            local own=observedTrees[y*world.w+x]
            if own and own.id==id then plantedAt=own.p end
        end
        if type(plantedAt)~="number" then return "no-timestamp" end
        local grow=tonumber(item.grow)
        if not grow or grow<0 then return "no-grow-data" end
        local remaining=plantedAt+grow-workspace:GetServerTimeNow()
        return remaining<=0 and "ready" or "growing",math.max(0,remaining)
    end
    readyTree=function(x,y)
        local production=env.ChliseHubDirtProduction
        if production and production.row and (x<2 or x>world.w-3) then return false end
        return treeStatus(x,y)=="ready"
    end
    -- Strict harvest cursor. A target is not discarded until its FG seed
    -- really disappears. Other ready trees cannot overtake this target.
    -- The entire world is only audited on startup, target completion,
    -- seed change, or the next scheduled maturity check.
    function rotation.matureHarvestTarget()
        local cached=rotation.harvestAuditGoal
        if cached and cached.fg==world.fg and cached.seed==seedId
            and readyTree(cached.x,cached.y) and _CHLHelpers.canBuild(cached.x,cached.y) then return cached end
        rotation.harvestAuditGoal=nil
        for y=world.h-2,0,-1 do
            for x=0,world.w-1 do
                if readyTree(x,y) and _CHLHelpers.canBuild(x,y) then
                    cached={x=x,y=y,fg=world.fg,seed=seedId}
                    rotation.harvestAuditGoal=cached
                    return cached
                end
            end
        end
    end
    local function orderedHarvestTarget()
        if harvestScanSeed~=seedId then
            harvestScanSeed=seedId;orderedHarvestGoal=nil;harvestScanAt=0
        end
        local locked=orderedHarvestGoal
        if locked and readyTree(locked.x,locked.y)
            and _CHLHelpers.canBuild(locked.x,locked.y)
            and (roamCooldown["harvest:"..(locked.y*world.w+locked.x)] or 0)<=os.clock() then
            return locked
        end
        orderedHarvestGoal=nil
        if os.clock()<harvestScanAt then return nil end
        local target=rotation.nearestTarget("harvest")
        harvestReadyFound=target~=nil
        local now=os.clock()
        local pending=rotation.harvestSelectionPendingUntil
        harvestScanAt=target and now or (pending and pending>now and math.min(pending,now+.2) or now+1)
        if target then
            orderedHarvestGoal={x=target.tx,y=target.ty,seed=seedId}
            print("[AUTO FARM NEAREST] harvest | row",target.ty,"X",target.tx)
        end
        return orderedHarvestGoal
    end
    -- In GrowBlox paired block/seed IDs are consecutive. Match names too
    -- to avoid classifying unrelated inventory items as the crop's block.
    cropBlockId=function()
        local selected=seedId and db[seedId]
        local candidate=seedId and db[seedId-1]
        if type(selected)~="table" or selected.kind~="seed"
            or type(candidate)~="table" or candidate.kind=="seed" then
            return nil
        end
        local function baseName(item)
            return tostring(item.name or ""):lower()
                :gsub("%s+seeds?$",""):gsub("%s+blocks?$","")
                :gsub("[^%w]","")
        end
        local a,b=baseName(selected),baseName(candidate)
        if a~="" and b~="" and a~=b then return nil end
        return seedId-1
    end
    -- Only ordinary Farm/Rotation loot planning consults these zones.
    -- They never enter ReservedDropTiles or the independent PNB collector.
    function _CHLHelpers.pnbLootZones(create)
        local key=tostring(rawget(world,"name") or "")
        if key=="" then return nil end
        local entry=config.Worlds[key] or config.Worlds[key:upper()]
        if not entry and create then entry={};config.Worlds[key]=entry end
        if type(entry)~="table" then return nil end
        if type(entry.ignoredPNBAreas)~="table" then
            if not create then return nil end
            entry.ignoredPNBAreas={}
        end
        return entry.ignoredPNBAreas
    end
    function _CHLHelpers.roamLootExcluded(d)
        if type(d)~="table" or type(d.x)~="number" or type(d.y)~="number" then return false end
        local zones=_CHLHelpers.pnbLootZones(false)
        if not zones then return false end
        local x,y=math.floor(d.x),math.floor(d.y)
        for _,zone in ipairs(zones) do
            if type(zone)=="table" and type(zone.x)=="number" and type(zone.y)=="number"
                and type(zone.radius)=="number" and zone.radius>=0 and zone.radius<=6
                and math.abs(x-zone.x)<=zone.radius and math.abs(y-zone.y)<=zone.radius then
                return true
            end
        end
        return false
    end
    function _CHLHelpers.addPNBLootZone(x,y,radius)
        if config.Paused or _CHLHelpers.worldPickerVisible() then return false,"World belum siap" end
        if type(x)~="number" or type(y)~="number" or type(radius)~="number"
            or x~=x or y~=y or radius~=radius or radius%1~=0 or radius<0 or radius>6
            or x%1~=0 or y%1~=0 or x<0 or y<0 or x>=world.w or y>=world.h then
            return false,"Koordinat/radius tidak valid (radius 0-6)"
        end
        local zones=_CHLHelpers.pnbLootZones(true)
        if not zones then return false,"World belum siap" end
        for _,zone in ipairs(zones) do
            if type(zone)=="table" and zone.x==x and zone.y==y then
                zone.radius=radius
                local saved=config.save(true)
                return true,saved and "Area diperbarui dan disimpan" or "Area aktif; penyimpanan gagal"
            end
        end
        if #zones>=24 then return false,"Maksimal 24 area per world" end
        zones[#zones+1]={x=x,y=y,radius=radius}
        local saved=config.save(true)
        return true,saved and "Area ditambahkan dan disimpan" or "Area aktif; penyimpanan gagal"
    end

    cropDrop=function(d)
        if type(d)~="table" then return false end
        if _CHLHelpers.roamLootExcluded(d) then return false end
        -- Rotation travel pursues selected crop stock only. The independent
        -- PNB collector still takes nearby gems through its own filter.
        local multi=nil
        if rotation.enabled or (multi and multi.enabled) then
            local selectedSeed,selectedBlock
            if rotation.enabled then
                selectedSeed,selectedBlock=rotation.selectedSeed,rotation.selectedBlock
            else
                selectedSeed,selectedBlock=multi.seed,multi.block
            end
            return d.id~=112 and ((selectedSeed~=nil and d.id==selectedSeed)
                or (selectedBlock~=nil and d.id==selectedBlock))
        end
        if farmBlockOnly then
            return d.id==112 or (farmBlockId and d.id==farmBlockId)
        end
        if not seedId then return false end
        if d.id==112 or d.id==seedId then return true end
        local block=cropBlockId()
        return block~=nil and d.id==block
    end
    local function seedInventory()
        local available={}
        local gameInv=_CHLHelpers.getGameInventory()
        if not gameInv or type(gameInv.slots)~="table" then
            if type(inv)=="table" and type(inv.slots)=="table" then
                gameInv=inv
            end
        end
        if gameInv and type(gameInv.slots)=="table" then
            for key,slot in pairs(gameInv.slots) do
                local id,count=nil,nil
                if type(slot)=="table" then
                    id=tonumber(slot.id or slot.itemId or slot.itemID)
                    count=tonumber(slot.n or slot.count or slot.amount or slot.qty)
                elseif type(slot)=="number" then
                    id=tonumber(key)
                    count=slot
                end
                if id and count and count>0 and db[id]
                    and db[id].kind=="seed" then available[id]=true end
            end
        end
        -- Seeds stored at the explicitly saved Drop Seed point should also
        -- be selectable even if the inventory currently has ZERO of them.
        local cfg=rotation.dropConfig()
        local point=type(cfg)=="table" and cfg.world==refs.worldKey()
            and cfg.points and cfg.points.seed
        local fn=rawget(world,"dropList")
        local stashX=type(point)=="table" and (point.dropX or point.x)
        local stashY=type(point)=="table" and (point.dropY or point.y)
        if type(stashX)=="number" and type(stashY)=="number"
            and type(fn)=="function" then
            local ok,drops=pcall(fn)
            if ok and type(drops)=="table" then
                for _,d in pairs(drops) do
        if _CHLHelpers.isHiddenCollectDrop(d) then continue end
                    if type(d)=="table" and type(d.id)=="number"
                        and type(d.x)=="number" and type(d.y)=="number"
                        and (tonumber(d.n) or 0)>0
                        and math.floor(d.x)==math.floor(stashX)
                        and math.floor(d.y)==math.floor(stashY)
                        and db[d.id] and db[d.id].kind=="seed" then
                        available[d.id]=true
                    end
                end
            end
        end
        local choices={}
        for id in pairs(available) do
            choices[#choices+1]=tostring(db[id].name or id).." ["..id.."]"
        end
        table.sort(choices)
        return choices
    end
    local function itemChoices(seeds,blocks,extra)
        local ids={}
        local gi=_CHLHelpers.getGameInventory()
        if not gi or type(gi.slots)~="table" then gi=inv end
        if gi and type(gi.slots)=="table" then
            for k,slot in pairs(gi.slots) do
                local id,n
                if type(slot)=="table" then
                    id=tonumber(slot.id or slot.itemId or slot.itemID)
                    n=tonumber(slot.n or slot.count or slot.amount or slot.qty)
                elseif type(slot)=="number" then id=tonumber(k);n=slot end
                local item=id and db[id]
                if n and n>0 and type(item)=="table"
                    and not item.lock and not item.area and not item.vend
                    and not item.display and item.kind~="tool"
                    and item.kind~="cloth" and item.kind~="clothes"
                    and item.kind~="consumable"
                    and ((seeds and item.kind=="seed")
                    or (blocks and item.kind~="seed")) then ids[id]=true end
            end
        end
        if extra and db[extra] then ids[extra]=true end
        local list={}
        for id in pairs(ids) do
            list[#list+1]=tostring(db[id].name or id).." ["..id.."]"
        end
        table.sort(list)
        return list
    end
    local function nearby()
        local state=_CHLHelpers.getState()
        local targets={}
        if not state then return targets end
        local px,py=math.floor(state.x),math.floor(state.y-0.475)
        for dy=-2,2 do
            for dx=-2,2 do
                local x,y=px+dx,py+dy
                if x>=0 and y>=0 and x<world.w and y+1<world.h
                    and _CHLHelpers.inRange(state,x,y) then
                    targets[#targets+1]={x=x,y=y}
                end
            end
        end
        return targets
    end
    -- premium.7: Plant must keep 1 tile away from the saved seed/block
    -- drop pile; planting next to it picked the 200-seed stack back up
    -- (20:44:18 log: SEED DEBIT WAIT 57 -> 200 at X1 next to pile X0).
    local function nearDropPile(x,y)
        local cfg=rotation.dropConfig()
        if type(cfg)=="table" and cfg.world==refs.worldKey() and type(cfg.points)=="table" then
            for _,name in ipairs({"seed","block","block2"}) do
                local pt=cfg.points[name]
                local px,py=type(pt)=="table" and (pt.dropX or pt.x),type(pt)=="table" and (pt.dropY or pt.y)
                if type(px)=="number" and type(py)=="number"
                    and math.abs(x-math.floor(px))<=1 and math.abs(y-math.floor(py))<=1 then
                    return true
                end
            end
        end
        local reserved=env.ChliseHubReservedDropTiles
        if type(reserved)=="table" then
            for dx=-1,1 do for dy=-1,1 do
                if reserved[(x+dx)..","..(y+dy)] then return true end
            end end
        end
        return false
    end
    function _CHLHelpers.inPNBPlantArea(x,y)
        local name=tostring(rawget(world,"name") or "")
        local entry=config.Worlds and config.Worlds[name]
        local key=refs.worldKey()
        local cfg=rotation.dropConfig()
        local point
        if type(cfg)=="table" and cfg.world==key then
            point=cfg.points and cfg.points.breakPoint
        else
            point=entry and entry.drop and entry.drop.points and entry.drop.points.breakPoint
        end
        if type(point)~="table" or type(point.x)~="number" or type(point.y)~="number"
            or point.x%1~=0 or point.y%1~=0 or point.x<0 or point.y<0
            or point.x>=world.w or point.y>=world.h
            or (point.world and point.world~=key) then return false end
        if x==point.x and y==point.y then return true end
        local groups
        if not config.AppliedWorld or config.AppliedWorld==name then
            groups={selectedOffsets or {},breakSelected or {},collectOrder or {}}
        else
            groups={entry and entry.place or {},entry and entry.breakGrid or {},entry and entry.collect or {}}
        end
        for _,offsets in ipairs(groups) do
            for _,offset in pairs(offsets) do
                if type(offset)=="table" and type(offset.dx)=="number" and type(offset.dy)=="number"
                    and x==point.x+offset.dx and y==point.y+offset.dy then return true end
            end
        end
        return false
    end
    local function plantSpot(x,y,includeLoot)
        if _CHLHelpers.inPNBPlantArea(x,y) then return false end
        if env.ChliseHubPileGuard~=false and nearDropPile(x,y) then return false end
        local production=env.ChliseHubDirtProduction
        if production and production.row and (y~=production.row or x<2 or x>world.w-3) then return false end
        -- A true planting spot must be empty, editable and have a physical,
        -- nonhazardous support tile. Don't interpret every empty map tile as farm.
        if x<0 or y<0 or x>=world.w or y+1>=world.h
            or _CHLHelpers.tileAt("fg",x,y)~=0 then return false end
        local below=_CHLHelpers.tileAt("fg",x,y+1)
        local item=below and db[below]
        if type(item)~="table" or below==0 or item.kind=="seed"
            or not (item.solid==true or item.platform==true)
            or item.deadly or item.hurts or item.laser
            or not _CHLHelpers.canBuild(x,y) then return false end
        if type(world.builderOk)=="function" then
            local ok,allowed=pcall(world.builderOk,x,y,true)
            if not ok or allowed==false then return false end
        end
        return true
    end

    -- Serpentine planting sweep. One Y row is locked until all valid X spots
    -- on that row have been planted or safely skipped. Then choose the next
    -- higher row and reverse horizontal direction.
    local function resetPlantSweep()
        rotation.nearestPlant=nil
        rotation.nearestDrop=nil
        plantSweep.row=nil
        plantSweep.ceiling=world.h-1
        plantSweep.dir=1
        plantSweep.cursor=nil
        plantSweep.lo=nil
        plantSweep.hi=nil
        plantSweep.skipped={}
        plantSweep.missed={}
        plantSweep.quickRetries={}
        plantSweep.attempts=0
        plantSweep.doneRows=0
        plantSweep.auditWait=0
        plantSweep.auditAttempts=0
        plantSweep.inflight={}
        plantSweep.pending={}
        plantSweep.firstConfirmedRow=nil
        plantSweep.firstStableAt=nil
        plantSweep.firstTarget=nil
        plantSweep.deferredLoot=plantSweep.deferredLoot or {}
        for key,target in pairs(plantSweep.deferredLoot) do
            if target.world~=refs.worldKey() then plantSweep.deferredLoot[key]=nil end
        end
        plantPending=nil
    end
    local function nextPlantTarget()
        if not plantOn or not seedId or _CHLHelpers.countItem(seedId)<=0 then return nil end
        local t=rotation.nearestPlant
        if t and plantSweep.inflight[t.key] then
            local dir=plantSweep.dir or 1
            for step=1,3 do
                local x=t.x+dir*step
                if x<0 or x>=world.w then break end
                local key=t.y*world.w+x
                if not plantSweep.inflight[key] and plantSpot(x,t.y,true)
                    and not routeSkipped(x,t.y)
                    and (roamCooldown["plant:"..key] or 0)<=os.clock() then
                    local ahead={x=x,y=t.y,key=key}
                    rotation.nearestPlant=ahead
                    plantSweep.cursor=x
                    return ahead
                end
            end
            return t
        end
        if t and plantSpot(t.x,t.y,true) and not routeSkipped(t.x,t.y)
            and (roamCooldown["plant:"..t.key] or 0)<=os.clock() then return t end
        rotation.nearestPlant=nil
        if next(plantSweep.inflight)~=nil then return nil end
        local goal=rotation.nearestTarget("plant")
        if not goal then plantSweep.row=nil;plantSweep.cursor=nil;return nil end
        t={x=goal.tx,y=goal.ty,key=goal.ty*world.w+goal.tx}
        local _,x=touchPosition()
        plantSweep.dir=t.x>=(x or t.x) and 1 or -1
        plantSweep.row=t.y;plantSweep.cursor=t.x
        -- Keep the row extent for existing cooldown and confirmation checks.
        plantSweep.lo=0;plantSweep.hi=world.w-1
        rotation.nearestPlant=t
        return t
    end
    -- Unlike nextPlantTarget(), this never advances the sweep cursor and
    -- still works when the bag has ZERO seeds.
    rotation.plantSpotFn=plantSpot
    local function hasPlantWork(fullWorld)
        if not plantOn or not seedId then return false end
        local production=env.ChliseHubDirtProduction
        for y=world.h-2,0,-1 do
            if not production or y==production.row then
                for x=0,world.w-1 do
                    if (not production or (x>=2 and x<=world.w-3))
                        and (fullWorld or not routeSkipped(x,y))
                        and not (plantSweep.deferredLoot and plantSweep.deferredLoot[y*world.w+x])
                        and plantSpot(x,y,true) then return true end
                end
            end
        end
        return false
    end
    -- Count physical planting spots in the WHOLE world (same predicate and
    -- rows as hasPlantWork(true)). Stops counting once `limit` is exceeded.
    -- Stored on `rotation` to avoid new locals in this large Farm proto.
    function rotation.countPlantSpots(limit)
        if not plantOn or not seedId then return 0 end
        local n=0
        for y=world.h-2,0,-1 do
            for x=0,world.w-1 do
                if plantSpot(x,y,true) then
                    n+=1
                    if n>limit then return n end
                end
            end
        end
        return n
    end
    -- Accept only the selected crop seed at/adjacent to the saved seed
    -- stash. Dropped items may settle one tile away from the saved marker.
    -- Never roam the entire world or take other items for a refill.
    local lastStashReport=0
    local function seedStashDrop()
        local config=rotation.dropConfig()
        local point=type(config)=="table" and config.world==refs.worldKey()
            and config.points and config.points.seed
        if type(point)~="table" or
            type(point.dropX or point.x)~="number" or
            type(point.dropY or point.y)~="number" then
            return nil,"no Drop Seed point"
        end
        local fn=rawget(world,"dropList")
        if type(fn)~="function" then return nil,"no dropList" end
        local ok,list=pcall(fn)
        if not ok or type(list)~="table" then return nil,"dropList error" end
        local tx=math.floor(point.dropX or point.x)
        local ty=math.floor(point.dropY or point.y)
        local best,bestDist=nil,math.huge
        local cropSeen=0
        local nearSeen=0
        local nearest=""
        for _,d in pairs(list) do
        if _CHLHelpers.isHiddenCollectDrop(d) then continue end
            if type(d)=="table" and tonumber(d.id)==seedId
                and type(d.x)=="number" and type(d.y)=="number"
                and (tonumber(d.n) or 0)>0 then
                cropSeen+=1
                local x,y=math.floor(d.x),math.floor(d.y)
                local delta=math.abs(x-tx)+math.abs(y-ty)
                if nearest=="" or delta<bestDist then
                    nearest=("(%d,%d) n=%s"):format(x,y,tostring(d.n))
                end
                if math.abs(x-tx)<=1 and math.abs(y-ty)<=1 then
                    nearSeen+=1
                    if type(d.uid)=="number"
                        and not d.taking
                        and not d.pending and not d.display
                        and delta<bestDist then
                        best=d
                        bestDist=delta
                    end
                end
            end
        end
        if best then
            if bestDist>0 and os.clock()-lastStashReport>8 then
                lastStashReport=os.clock()
                print("[AUTO FARM REFILL] Stash seed settled adjacent",
                    tx,ty,"->",math.floor(best.x),math.floor(best.y),
                    "| ID",seedId,"| n",best.n)
            end
            return best
        end
        if os.clock()-lastStashReport>8 then
            lastStashReport=os.clock()
            print("[AUTO FARM REFILL DIAG] stash",tx,ty,"| seed",seedId,
                "| selected crop piles in world",cropSeen,
                "| around stash",nearSeen,"| candidate",nearest~="" and nearest or "none")
        end
        return nil,("no selected seed ID %s near Drop Seed (%d,%d)")
            :format(tostring(seedId),tx,ty)
    end

    local function finishPlantTarget(target,reason)
        if not target or target.y~=plantSweep.row then return end
        if reason=="planted" then
            plantSweep.missed[target.key]=nil
            plantSweep.quickRetries[target.key]=nil
        else
            plantSweep.missed[target.key]=target.x
            local tried=(plantSweep.quickRetries[target.key] or 0)+1
            plantSweep.quickRetries[target.key]=tried
            -- Mid-row QUICK RETURN removed (caused back-and-forth); the
            -- bounded end-of-row return pass revisits misses instead.
            if false then
                -- Immediate return for a missed tile. Do not allow the
                -- cursor to pass it, but bound retries to avoid a loop.
                plantSweep.skipped[target.key]=nil
                unreachable.tiles[target.key]=nil
                unreachable.rows[target.y]=nil
                roamCooldown["plant:"..tostring(target.key)]=nil
                navFailures["plant:"..tostring(target.key)]=nil
                plantSweep.cursor=target.x
                nextAction=os.clock()+0.25
                print("[AUTO FARM PLANT MISS] Y",target.y,"X",target.x,
                    "|",tostring(reason),"| QUICK RETURN",tried)
                return
            end
            plantSweep.skipped[target.key]=true
            plantSweep.attempts+=1
            print("[AUTO FARM PLANT DEFER] Y",target.y,"X",target.x,
                "| recorded for row audit after quick retry")
            local unreachableReason=reason=="no safe reachable standing path"
                or reason=="route retries exhausted"
            local nativeRejected=reason=="3 unconfirmed native placements"
                or reason=="native place rejected 3x"
            if nativeRejected and _CHLHelpers.hasDropAtPlaceTile(target.x,target.y,true)==true then
                plantSweep.deferredLoot=plantSweep.deferredLoot or {}
                plantSweep.deferredLoot[target.key]={x=target.x,y=target.y,world=refs.worldKey()}
                print("[AUTO FARM PLANT DEFER LOOT]",target.x,target.y,"| retry after Collect")
            end
            if unreachableReason or nativeRejected then
                -- A native Place which repeatedly left FG empty is not a
                -- successful planting opportunity for the next second.
                -- Keep it in row audit, but don't hammer it indefinitely.
                unreachable.tiles[target.key]=os.clock()+
                    (nativeRejected and 30 or 45)
                if nativeRejected then
                    print("[AUTO FARM PLANT COOLDOWN]",target.x,target.y,
                        "| 30s | native Place did not confirm FG")
                end
                -- A short isolated planting row (such as Y43 X0..4 in the
                -- logs) needn't spend several seconds retrying each tile.
                -- Skip ONLY this compact row briefly, not a large row.
                if plantSweep.lo and plantSweep.hi
                    and plantSweep.hi-plantSweep.lo<=4 then
                    unreachable.rows[target.y]=os.clock()+45
                    print("[AUTO FARM FAST SKIP] compact unreachable row",
                        target.y,"| temporary 45s cache")
                end
            end
            local deferred=plantSweep.deferredLoot and plantSweep.deferredLoot[target.key]
            if deferred then deferred.rowCooldown=unreachable.rows[target.y] end
            print("[AUTO FARM PLANT] Skip X",target.x,"Y",target.y,
                "|",tostring(reason))
        end
        if rotation.nearestPlant and rotation.nearestPlant.key==target.key then
            rotation.nearestPlant=nil
        end
        if reason~="planted" then
            roamCooldown["plant:"..target.key]=os.clock()+
                (reason=="unconfirmed" and 0.5 or 12)
        end
        plantSweep.cursor=nil
        plantSweep.row=nil
    end


    -- GrowBlox native place changes FG but does not always debit inventory.
    -- Reconcile exactly ONCE per confirmed plant tile, never per attempt.
    -- This is guarded by world and tile state and a session-local receipt.
    local debitedPlantTiles=setmetatable({}, {__mode="k"})
    local seedDebitLogN=0
    local function reconcilePlantSeed(id,before,x,y)
        local receipts=debitedPlantTiles[world]
        if not receipts then
            receipts={}
            debitedPlantTiles[world]=receipts
        end
        local key=tostring(x)..":"..tostring(y)..":"..tostring(id)
        if receipts[key] then return end
        if _CHLHelpers.tileAt("fg",x,y)~=id then return end
        local current=_CHLHelpers.countItem(id)
        if current<before then
            receipts[key]=true
            print("[AUTO FARM SEED NATIVE DEBIT]",id,
                before,"->",current,"|",x,y)
            return
        end
        if current>before then
            -- A pickup/refill raced with planting; never infer a debit.
            print("[AUTO FARM SEED DEBIT WAIT]",id,
                before,"->",current,"|",x,y)
            return
        end
        local bag=_CHLHelpers.getGameInventory()
        if not bag or type(bag.remove)~="function" then
            warn("[AUTO FARM SEED] Native inventory:remove unavailable",id)
            return
        end
        -- Mark before invoking the native method to avoid re-entrant double
        -- removal. Receipt is cleared on failure for a future retry.
        receipts[key]=true
        local ok,err=pcall(function() bag:remove(id,1) end)
        if not ok then
            receipts[key]=nil
            warn("[AUTO FARM SEED] remove failed",id,err)
            return
        end
        _CHLHelpers.refreshInventoryGui(bag)
        -- v1.0.146: one print per planted tile spammed the Delta console.
        seedDebitLogN+=1
        if env.ChliseHubVerbose or seedDebitLogN%10==1 then
            print("[AUTO FARM SEED CONFIRMED DEBIT]",id,
                before,"->",_CHLHelpers.countItem(id),"|",x,y,"| #",seedDebitLogN)
        end
    end

    -- Nonblocking farming action pump. Native placement/punch is issued as
    -- the avatar moves; delayed world confirmation is checked on later ticks.
    -- No task.wait here, no click/tap spam, one action per live target.
    moveFarmAction=function(run,inMotion)
        _CHLHelpers.hitchMark("moveFarmAction")
        if not alive() or ownRun~=run or dropPause or guardPaused
            or running or breakRunning then return false end
        if rotation.farmDropping or (rotation.enabled and rotation.mode~="farm") then return false end
        if phase=="harvest" and rotation.harvestBlocked() then return false end
        local state,px,py=touchPosition()
        if not state or not state.grounded then return false end
        local production=env.ChliseHubDirtProduction
        if production and phase=="harvest" and _CHLHelpers.countItem(production.material)>=(production.cycle and production.cycle.mode=="seed" and 200 or production.goal) then return false end
        local now=os.clock()
        if phase=="plant" and plantOn and seedId then
            -- Pipelined Plant: keep walking while earlier placements await
            -- native FG confirmation (max 3 in flight, 0.45s each). An
            -- unconfirmed first tile retries in place before the pipeline opens;
            -- later misses use the bounded end-of-row return pass.
            local pend=plantSweep.pending
            local inflight=plantSweep.inflight
            local resolved=false
            for i=#pend,1,-1 do
                local p=pend[i]
                if now-p.at>=0.13 and _CHLHelpers.tileAt("fg",p.x,p.y)==p.id then
                    -- Calibrate the confirm timeout from REAL latencies.
                    local lat=plantSweep.lat or {}
                    plantSweep.lat=lat
                    lat[#lat+1]=now-p.at
                    if #lat>30 then table.remove(lat,1) end
                    if #lat>=8 then
                        local sorted=table.clone(lat)
                        table.sort(sorted)
                        local p90=sorted[math.max(1,math.ceil(#sorted*0.9))]
                        plantSweep.timeout=math.clamp(p90*1.5+0.1,0.35,1.2)
                    end
                    plantSweep.confirms=(plantSweep.confirms or 0)+1
                    if plantSweep.confirms%25==0 then
                        print(("[AUTO FARM PLANT LATENCY] samples %d | last %.2fs | timeout %.2fs"):format(
                            #lat,now-p.at,plantSweep.timeout or 0.45))
                    end
                    table.remove(pend,i)
                    inflight[p.key]=nil
                    reconcilePlantSeed(p.id,p.stock,p.x,p.y)
                    if p.productionBudget and production and production.cycle then
                        production.cycle.remaining=math.max(0,production.cycle.remaining-1)
                        if production.saveCycle then production.saveCycle(false) end
                    end
                    observedTrees[p.y*world.w+p.x]={
                        id=p.id,p=workspace:GetServerTimeNow()
                    }
                    plantRetries[p.key]=nil
                    plantSweep.skipped[p.key]=nil
                    unreachable.tiles[p.key]=nil
                    roamCooldown["plant:"..p.key]=nil
                    navFailures["plant:"..p.key]=nil
                    plantSweep.firstConfirmedRow=p.y
                    planted+=1
                    local _,hereX,hereY=touchPosition()
                    if hereX and hereY then
                        lastPlantLocation={x=hereX,y=hereY}
                    end
                    finishPlantTarget({x=p.x,y=p.y,key=p.key},"planted")
                    status("Plant moving | row "..p.y.." X "..p.x)
                    resolved=true
                elseif now-p.at>(plantSweep.timeout or 0.45) then
                    table.remove(pend,i)
                    inflight[p.key]=nil
                    local tried=(plantRetries[p.key] or 0)+1
                    plantRetries[p.key]=tried
                    if tried>=3 then
                        plantRetries[p.key]=nil
                        finishPlantTarget({x=p.x,y=p.y,key=p.key},
                            "3 unconfirmed native placements")
                        print("[AUTO FARM PLANT] Skip after retries",p.x,p.y,
                            "| FG",_CHLHelpers.tileAt("fg",p.x,p.y),"| seed",_CHLHelpers.countItem(p.id))
                    elseif plantSweep.firstConfirmedRow~=p.y then
                        plantSweep.cursor=p.x
                        nextAction=now+0.25
                        print("[AUTO FARM FIRST PLANT RETRY]",tried,"/3 |",p.x,p.y)
                    else
                        finishPlantTarget({x=p.x,y=p.y,key=p.key},"unconfirmed")
                        print("[AUTO FARM PLANT UNCONFIRMED]",tried,"/3 |",
                            p.x,p.y,"| left for end-of-row pass")
                    end
                    resolved=true
                end
            end
            -- Movement steering caps at the NEWEST in-flight tile (+0.7), so
            -- the avatar keeps walking while older placements confirm.
            plantPending=pend[#pend]
            if #pend>=(tonumber(env.ChliseHubPlantInflight) or 12) then return resolved end
            if production and production.cycle and
                (production.cycle.remaining<=#pend
                    or _CHLHelpers.countItem(seedId)-#pend<=(production.reserveSeed or 0)) then return resolved end
            if now<nextAction or _CHLHelpers.countItem(seedId)-#pend<=0 then return resolved end
            local t=plantSweep.firstTarget or nextPlantTarget()
            if t and plantSweep.deferredLoot and plantSweep.deferredLoot[t.key] then return resolved end
            if t and inflight[t.key] then return resolved end
            if not t or t.y~=py or not plantSpot(t.x,t.y)
                or not _CHLHelpers.inRange(state,t.x,t.y) then return resolved end
            -- Right after a Direct landing a tile 2 away was rejected:
            -- only plant adjacent tiles until the first one confirms.
            if now<(plantSweep.nearOnlyUntil or 0) and math.abs(t.x-px)>1 then return resolved end
            local stock=_CHLHelpers.countItem(seedId)
            if stock<=0 then return resolved end
            local ok,ret=pcall(refs.place,"fg",t.x,t.y,seedId,false,false)
            if ok and ret~=false then
                pend[#pend+1]={x=t.x,y=t.y,key=t.key,id=seedId,stock=stock,at=now,
                    productionBudget=production and production.cycle~=nil}
                inflight[t.key]=true
                plantPending=pend[#pend]
                nextAction=now+plantMs/1000
                if inMotion and (not rotation.enabled or planted%12==0) then
                    print("[AUTO FARM MOVING PLANT] Y",t.y,"X",t.x)
                end
            else
                local failed=(plantRetries[t.key] or 0)+1
                plantRetries[t.key]=failed
                if failed>=3 then
                    finishPlantTarget(t,"native place rejected 3x")
                    plantRetries[t.key]=nil
                else
                    print("[AUTO FARM PLANT RETRY]",failed,"/3 |",t.x,t.y)
                end
                nextAction=now+0.30
            end
            return true
        elseif phase=="harvest" and harvestOn and type(punch)=="function" then
            if harvestPending then
                local p=harvestPending
                if _CHLHelpers.tileAt("fg",p.x,p.y)==0 then
                    harvested+=1
                    observedTrees[p.y*world.w+p.x]=nil
                    local receipts=debitedPlantTiles[world]
                    if receipts then receipts[p.x..":"..p.y..":"..seedId]=nil end
                    -- Only invalidate the global target after a confirmed
                    -- removal. Do not rescan it during the active row sweep.
                    if not harvestSweep.active then
                        orderedHarvestGoal=nil
                        harvestScanAt=0
                    end
                    harvestPending=nil
                elseif now-p.at>0.75 then
                    if now-phaseActionLast>1.5 then
                        phaseActionLast=now
                        print("[AUTO FARM HARVEST UNCONFIRMED]",p.x,p.y,
                            "| crop still in native world data")
                    end
                    harvestPending=nil
                else
                    return true
                end
            end
            if now<nextAction then return false end
            local pick=nil
            if harvestSweep.active and inMotion then
                -- Local 5-tile reach probe, not a 100x60 scan or movement
                -- decision. Prioritize nearby trees in travel direction.
                local mid=math.floor(state.x)
                local y=harvestSweep.row
                local dir=harvestSweep.dir
                for offset=-1,2 do
                    local x=mid+offset*dir
                    if x>=0 and x<world.w
                        and _CHLHelpers.tileAt("fg",x,y)==seedId
                        and readyTree(x,y) and _CHLHelpers.canBuild(x,y)
                        and _CHLHelpers.inRange(state,x,y) then
                        pick={x=x,y=y}
                        break
                    end
                end
            else
                pick=orderedHarvestTarget()
            end
            if not pick or not readyTree(pick.x,pick.y)
                or not _CHLHelpers.canBuild(pick.x,pick.y)
                or not _CHLHelpers.inRange(state,pick.x,pick.y) then return false end
            if not env.ChliseHubDirtProduction then
                _CHLHelpers.markPNBBreak(pick.x,pick.y,"fg")
            end
            local ok,ret=pcall(punch,pick.x,pick.y,true,nil)
            if ok and ret~=false then
                harvestPending={x=pick.x,y=pick.y,at=now}
                nextAction=now+harvestMs/1000
                if inMotion and harvested%12==0 then
                    print("[AUTO FARM MOVING HARVEST] Y",pick.y,"X",pick.x)
                end
                return true
            end
        end
        return false
    end

    -- Safe multi-level pathfinding based on walk / jump / fall / gap movement.
    -- Every route is built for actual harvest, planting or touch-collect work.
    local function standable(x,y)
        return touchGround(x,y)
    end
    local function clearAir(x,y)
        return farmPassable(x,y)
    end

    _CHLHelpers.workerJump=(function()
local J={}
function J.capability(p,db,fallback)
 local power,air=1,0
 local ui=p and p.invUI
 if ui and type(ui.jumpPower)=='function' then
  local ok,v=pcall(ui.jumpPower)
  if ok and type(v)=='number' and v>0 and v<math.huge then power=v end
 end
 if p and type(p.wornWings)=='function' and ui and type(ui.airJumpLimit)=='function' then
  local ok,id=pcall(p.wornWings)
  local item=ok and db[id]
  if item then
   local valid,n=pcall(ui.airJumpLimit,item)
   if valid and type(n)=='number' and n==n then air=math.clamp(math.floor(n),0,2) end
  end
 end
 local jump=(p and p.JUMP or fallback.JUMP)*power
 local grav=p and p.GRAV or fallback.GRAV
 if grav<=0 then grav=fallback.GRAV end
 local single=jump^2/(2*math.max(1,grav))
 -- Leave height for releasing the key before each native air jump.
 return {single=single,rise=single*(1+air)-air*.25,air=air}
end
function J.begin(capability,used)
 return {cap=capability,used=used or 0,initial=used or 0}
end
function J.update(c,s,t,input,feet,used)
 local rising=(s.vy or 0)<-.15
 if s.grounded then input.jump=true;return false end
 if c.releaseAt then
  if t-c.releaseAt<.065 then input.jump=false;return true end
  input.jump=true
  if (used or 0)>c.used or (s.vy or 0)<-3 then
   c.used=used or c.used+1;c.releaseAt=nil
  elseif t-c.releaseAt>.35 then
   c.used=c.initial+c.cap.air;c.releaseAt=nil
  end
  return true
 end
 if s.y>feet and (s.vy or 0)>=-2 and c.used-c.initial<c.cap.air then
  c.releaseAt=t;input.jump=false;return true
 end
 input.jump=s.y>feet-.20 and rising
 return false
end
return J

    end)()
    -- Full-world work scan + best reachable standing tile. No small XY window.
    -- Based on Zekio's work-target -> safe-stand -> path ordering.
    local function roamPath(run,plantTarget,specialGoal)
        _CHLHelpers.hitchMark("roamPath")
        local state,hx,hy=touchPosition()
        if not state or state.grounded==false then return nil,"not grounded" end
        local W,H=world.w,world.h
        local workerJump=specialGoal and specialGoal.workerNativeJump
            and _CHLHelpers.workerJump.capability(directPhysics,db,farmPhysics)
        local workerRise=workerJump and math.floor(workerJump.rise-.07)
        local start=hy*W+hx
        local clock=os.clock()
        local nearest=specialGoal and specialGoal.kind=="nearest"
        local scanned=0
        local counts={harvest=0,plant=0,drop=0,trees=0,
            selected=0,existing=0,growing=0,noTime=0,noGrowth=0,other=0}
        local goals={}
        if phase=="harvest" and not (rotation.enabled or harvestOn) then phase = (plantOn and "plant") or (collectOn and "collect") or "plant" end
        local canPlant=phase=="plant" and plantOn and seedId and _CHLHelpers.countItem(seedId)>0
        local function current()
            return alive() and ownRun==run and (roamOn or nearest)
                and env.ChliseHubFarmGeneration==gen
                and not dropPause and not guardPaused
                and not running and not breakRunning
        end
        -- Cache native tile collision within this route-planning pass.
        local passableCache,supportCache={},{}
        local function open(x,y)
            local bounds=specialGoal and specialGoal.bounds
            if bounds and (x<bounds.minX or x>bounds.maxX
                or y<bounds.minY or y>bounds.maxY) then return false end
            if x<0 or x>=W or y<0 or y>=H then return false end
            local id=y*W+x
            if passableCache[id]==nil then
                passableCache[id]=farmPassable(x,y)
            end
            return passableCache[id]
        end
        local function support(x,y)
            if x<0 or x>=W or y<0 or y+1>=H then return false end
            local id=y*W+x
            if supportCache[id]==nil then
                local item=db[_CHLHelpers.tileAt("fg",x,y+1) or 0]
                supportCache[id]=open(x,y) and item~=nil
                    and (item.solid==true or item.platform==true)
                    and not item.deadly and not item.hurts and not item.laser
            end
            return supportCache[id]
        end
        local function stand(x,y)
            return open(x,y) and support(x,y)
        end

        local function lowerLanding(x,y)
            local landingY=y+1
            while landingY<H-1 and open(x,landingY) do
                if support(x,landingY) then return landingY end
                landingY+=1
            end
            return nil
        end

        local function descentClear(x,fromY,toY)
            for y=fromY+1,toY do
                if not open(x,y) then return false end
                local item=db[_CHLHelpers.tileAt("fg",x,y) or 0]
                if item and item.platform==true then return false end
            end
            return true
        end

        local function workGoal(kind,tx,ty,uid,priorityPenalty,rowLo,rowHi)
            local key=kind..":"..tostring(uid or (ty*W+tx))
            if clock<(roamCooldown[key] or 0) then return end
            local penalty=priorityPenalty or
                (kind=="plant" and 8 or (kind=="harvest" and 2 or 0))
            if nearest then
                -- Lower rows first; within a row use actual navigation cost.
                penalty=(H-1-ty)*W*H*10+math.abs(tx+0.5-state.x)*0.001
            end
            if kind=="drop" or kind=="refill" then
                -- Prefer standing on the drop row. If it floats one row above
                -- a safe floor, visit that floor and collect with a short hop.
                local sy=stand(tx,ty) and ty or (stand(tx,ty+1) and open(tx,ty) and ty+1 or nil)
                if sy then
                    local idx=sy*W+tx
                    if (roamOn or idx==start) then
                        local existing=goals[idx]
                        if not existing or penalty<existing.penalty then
                            goals[idx]={key=key,kind=kind,tx=tx,ty=ty,penalty=penalty,uid=uid,rowLo=rowLo,rowHi=rowHi}
                        end
                    end
                end
            else
                -- Plant AND Harvest work on exactly the crop's Y row.
                -- A ÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂÃÂ±2-row harvest goal could make the avatar travel above
                -- or below the crop, bypassing the continuous row sweep.
                -- Find a standable adjacent X on the SAME row; if none is
                -- accessible, wait/replan rather than harvesting off-row.
                local firstY=ty
                local lastY=ty
                for sy=firstY,lastY do
                    for sx=math.max(0,tx-2),math.min(W-1,tx+2) do
                        local dx,dy=tx-sx,ty-sy
                        local plantApproach=kind~="plant" or
                            math.abs(dx)<=1
                        if plantApproach and dx*dx+dy*dy<=5.7 and stand(sx,sy) then
                            local idx=sy*W+sx
                            if (roamOn or idx==start) then
                                local existing=goals[idx]
                                if not existing or penalty<existing.penalty then
                                    goals[idx]={key=key,kind=kind,tx=tx,ty=ty,penalty=penalty,uid=uid,rowLo=rowLo,rowHi=rowHi}
                                end
                            end
                        end
                    end
                end
            end
        end
        -- Refill/return tasks take priority over ordinary farm work.
        if nearest and specialGoal.work~="drop" then
            local kind=specialGoal.work
            local production=env.ChliseHubDirtProduction
            for y=H-2,0,-1 do
                if (not production or y==production.row or kind=="harvest")
                    and (not specialGoal.row or y==specialGoal.row) then
                    local candidates={}
                    for x=0,W-1 do
                        local key=y*W+x
                        if (not production or (x>=2 and x<=W-3))
                            and (kind=="plant" and canPlant and plantSpot(x,y,true)
                                and not routeSkipped(x,y)
                                and (roamCooldown["plant:"..key] or 0)<=clock
                                and not plantSweep.inflight[key]
                                and not (plantSweep.deferredLoot and plantSweep.deferredLoot[key])
                                or kind=="harvest" and harvestOn and readyTree(x,y)
                                    and _CHLHelpers.canBuild(x,y)
                                    and (roamCooldown["harvest:"..key] or 0)<=clock) then
                            counts[kind]+=1
                            candidates[#candidates+1]=x
                        end
                    end
                    local lo,hi=candidates[1],candidates[#candidates]
                    for _,x in ipairs(candidates) do
                        local edge=not specialGoal.edges or
                            (specialGoal.dir==1 and x==lo)
                            or (specialGoal.dir==-1 and x==hi)
                            or (not specialGoal.dir and (x==lo or x==hi))
                        if edge then workGoal(kind,x,y,nil,nil,lo,hi) end
                    end
                end
            end
        elseif specialGoal and specialGoal.kind=="return" then
            local x,y=specialGoal.x,specialGoal.y
            if stand(x,y) then
                local idx=y*W+x
                if idx~=start then
                    goals[idx]={key="return:"..idx,kind="return",
                        tx=x,ty=y,penalty=0}
                end
            end
        elseif specialGoal and specialGoal.kind=="drop" then
            counts.drop=1
            workGoal("drop",specialGoal.x,specialGoal.y,specialGoal.uid)
        elseif specialGoal and specialGoal.kind=="refill" then
            counts.drop=1
            workGoal("refill",math.floor(specialGoal.x),
                math.floor(specialGoal.y),specialGoal.uid)
        -- Plant: ONE selected tile on the locked row.
        elseif canPlant and plantTarget and plantSpot(plantTarget.x,plantTarget.y,true) then
            counts.plant=1
            workGoal("plant",plantTarget.x,plantTarget.y)
        elseif not specialGoal and phase=="harvest" then
            -- Single ordered goal shared with the punch pump.
            -- No competing nearest-tree route, no jumping over earlier trees.
            local wanted=orderedHarvestTarget()
            if wanted then
                counts.selected=1
                counts.harvest=1
                counts.trees=1
                workGoal("harvest",wanted.x,wanted.y)
            end
        end
                -- v1.0.111: in Harvest too, loot the row sweep cannot reach
        -- (fell to the row below / onto a separate edge platform) becomes
        -- a low-priority roam goal, picked after the ready trees.
        if collectOn and nearest and specialGoal.work=="drop"
            and type(rawget(world,"dropList"))=="function" then
            local ok,drops=pcall(world.dropList)
            if ok and type(drops)=="table" then
                local eligible={}
                local bottomRow=-1
                for _,d in pairs(drops) do
        if _CHLHelpers.isHiddenCollectDrop(d) then continue end
                    if type(d)=="table" and type(d.uid)=="number"
                        and type(d.x)=="number" and type(d.y)=="number"
                        and type(d.id)=="number" and (tonumber(d.n) or 0)>0
                        and d.armed~=false and not d.taking and not d.pending and not d.display
                        and not reservedAutoDropPile(d) and cropDrop(d)
                        and (touchCooldown[d.uid] or 0)<=clock
                        and (d.id==112 or _CHLHelpers.countItem(d.id)<200) then
                        local x,y=math.floor(d.x),math.floor(d.y)
                        if x>=0 and x<W and y>=0 and y<H-1 then
                            eligible[#eligible+1]={x=x,y=y,uid=d.uid}
                            if y>bottomRow then bottomRow=y end
                        end
                    end
                end
                counts.drop=#eligible
                local edges={}
                for _,d in ipairs(eligible) do
                    if (roamCooldown["drop:"..d.uid] or 0)<=clock then
                        local row=edges[d.y] or {lo=d.x,hi=d.x}
                        row.lo=math.min(row.lo,d.x);row.hi=math.max(row.hi,d.x)
                        edges[d.y]=row
                    end
                end
                for _,d in ipairs(eligible) do
                    -- Strong preference for lower rows. Leave higher-row
                    -- alternatives reachable if a lower row is blocked.
                    -- Y increases downward in Growblox world coordinates.
                    local higherRows=bottomRow-d.y
                    local row=edges[d.y]
                    if row and (not specialGoal.row or specialGoal.row==d.y)
                        and (not specialGoal.edges
                            or (specialGoal.dir==1 and d.x==row.lo)
                            or (specialGoal.dir==-1 and d.x==row.hi)
                            or (not specialGoal.dir and (d.x==row.lo or d.x==row.hi))) then
                        workGoal("drop",d.x,d.y,d.uid,
                            higherRows*90+((phase=="harvest" and not (hy and math.abs(d.y-hy)<=1)) and 600 or 0),row.lo,row.hi)
                    end
                end
            end
        end
        if phase=="harvest" and os.clock()-harvestAuditAt>9 then
            harvestAuditAt=os.clock()
            print("[AUTO FARM HARVEST AUDIT] Selected seed",seedId or "-",
                "| selected trees",counts.selected,
                "| existing before Farm",counts.existing,
                "| harvest-ready",counts.harvest,
                "| growing",counts.growing,
                "| missing timestamp",counts.noTime,
                "| missing grow",counts.noGrowth,
                "| other species",counts.other,
                "| block ID",cropBlockId() or "unverified",
                "| tree map",treeData~=nil)
        end
        if not current() then return nil,"cancelled" end
        local goalTotal,nearestBottom=0,-1
        for _,goal in pairs(goals) do
            goalTotal+=1
            nearestBottom=math.max(nearestBottom,goal.ty)
        end
        if goalTotal==0 then
            return nil,("no standable goals | world trees %d ready %d plant %d drop %d"):format(
                counts.trees,counts.harvest,counts.plant,counts.drop)
        end

        -- TEST38 physical arc predicate for dynamically scanned world.
        local function longArc(x,y,bx,by)
            if bx<0 or bx>=W or by<0 or by>=H-1 then return false end
            if not stand(bx,by) or not open(bx,by-1) then return false end
            -- Horizontal velocity followed by gravity cannot pass a platform underneath.
            if by>y and not descentClear(bx,y,by) then return false end
            if not open(x,y-1) or not open(x,y-2) then return false end
            local dx,dy=bx-x,by-y
            local dist=math.abs(dx)
            if dist<2 or dist>5 or dy < -2 or dy>3 then return false end
            if dist==5 and dy<0 then return false end
            local maxRise=math.min(2,
                farmPhysics.JUMP*farmPhysics.JUMP/
                (2*math.max(1,farmPhysics.GRAV)))
            if maxRise+dy<0 then return false end
            -- Unit-gravity timing keeps the entire arc below the two-tile apex.
            local takeoff=math.sqrt(2*maxRise)
            local landingTime=takeoff+math.sqrt(2*(maxRise+dy))
            -- Sample spacing <=5/12 tile, overlapping native 0.6 body width.
            -- Halve costly ItemDB queries for each speculative long arc.
            for step=0,12 do
                local t=step/12
                local center=x+0.5+dx*t
                local elapsed=landingTime*t
                local feet=y+0.999-takeoff*elapsed+0.5*elapsed*elapsed
                local hw=farmPhysics.HW+0.035
                local top=math.floor(feet-farmPhysics.H-0.035+0.001)
                local bottom=math.floor(feet-0.001)
                for ty=top,bottom do
                    for tx=math.floor(center-hw),math.floor(center+hw) do
                        if not open(tx,ty) then return false end
                    end
                end
            end
            return true
        end
        -- Weighted Dijkstra. Movement costs prefer walking, then short jumps,
        -- before long falls/gaps; no teleport or automatic block placement.
        local heap,heapN={},0
        local function push(node,priority)
            heapN+=1
            local i=heapN
            while i>1 do
                local p=math.floor(i/2)
                if heap[p].cost<=priority then break end
                heap[i]=heap[p]
                i=p
            end
            heap[i]={id=node,cost=priority}
        end
        local function pop()
            if heapN==0 then return nil,nil end
            local top=heap[1]
            local tail=heap[heapN]
            heap[heapN]=nil
            heapN-=1
            if heapN>0 then
                local i=1
                while i*2<=heapN do
                    local child=i*2
                    if child+1<=heapN and heap[child+1].cost<heap[child].cost then
                        child+=1
                    end
                    if tail.cost<=heap[child].cost then break end
                    heap[i]=heap[child]
                    i=child
                end
                heap[i]=tail
            end
            return top.id,top.cost
        end
        local costs={[start]=0}
        local previous,edgeKind={},{}
        local settled={}
        local best,bestScore=nil,math.huge
        local expanded=0
        local maxExpand=math.min(W*H,4800) -- bound navigation CPU
        local function offer(x,y,from,kind,cost)
            if not stand(x,y) then return end
            local idx=y*W+x
            local edgeKey=tostring(from)..">"..tostring(idx)..":"..kind
            if (failedEdges[edgeKey] or 0)>os.clock() then return end
            local nextCost=costs[from]+cost
            if not settled[idx] and (costs[idx]==nil or nextCost<costs[idx]) then
                costs[idx]=nextCost
                previous[idx]=from
                edgeKind[idx]=kind
                push(idx,nextCost)
            end
        end
        push(start,0)
        while heapN>0 and expanded<maxExpand and current() do
            local idx,priority=pop()
            if not settled[idx] and priority==costs[idx] then
                settled[idx]=true
                if priority>bestScore or (nearest and best
                    and goals[best].ty==nearestBottom
                    and priority>costs[best]+math.abs(goals[best].tx+0.5-state.x)*0.001) then break end
                local goal=goals[idx]
                local x,y=idx%W,math.floor(idx/W)
                local reverseCost=not nearest and (y==hy and (x-hx)*preferredDir<0) and 5 or 0
                if goal and priority+goal.penalty+reverseCost<bestScore then
                    best=idx
                    bestScore=priority+goal.penalty+reverseCost
                end
                -- v1.0.171: straight jump UP through a one-way platform
                -- on the same column (platform shafts/stairs; ref n4th).
                if open(x,y-1) then
                    local jumpRise=workerRise or math.min(2,math.floor(
                        farmPhysics.JUMP*farmPhysics.JUMP/
                        (2*math.max(1,farmPhysics.GRAV))-0.07))
                    for up=1,jumpRise do
                        if not open(x,y-up) then break end
                        if open(x,y-up+1) and support(x,y-up)
                                and (open(x,y-up-1) or (specialGoal and specialGoal.workerNativeJump
                                    and farmBodyClear(x+.5,y-up+.999,.005))) then
                            offer(x,y-up,idx,"jump",2+1.5*up)
                        end
                    end
                end
                for _,dir in ipairs({-1,1}) do
                    local nx=x+dir
                    if open(nx,y) then
                        if support(nx,y) then
                            offer(nx,y,idx,"walk",1)
                        else
                            -- One missing support tile: try straight traversal
                            -- before jumping. Real physics determines if it works.
                            local bx=x+2*dir
                            local velocityGap=directPhysics and not (specialGoal and specialGoal.physicalOnly)
                            local gapClear=velocityGap and directSegment(x+0.5,y+0.999,bx+0.5,y+0.999)
                                or (not velocityGap and open(nx,y-1) and open(bx,y-1))
                            if open(nx,y) and open(bx,y) and support(bx,y) and gapClear then
                                offer(bx,y,idx,"walkGap",2.15)
                            end
                            -- Follow this open fall column to its first landing.
                            local fy=lowerLanding(nx,y)
                            if fy then
                                offer(nx,fy,idx,"fall",1.5+0.55*(fy-y))
                            end
                            -- Jump over one or two missing floor tiles.
                            if open(x,y-1) and open(x,y-2) then
                                for dist=2,3 do
                                    local mx=x+dir*(dist-1)
                                    if not open(mx,y) or not open(mx,y-1)
                                        or not open(mx,y-2) then break end
                                    local bx=x+dir*dist
                                    if open(bx,y-1) and open(bx,y-2) then
                                        for down=0,2 do
                                            if not open(bx,y+down) then break end
                                            if support(bx,y+down) then
                                                if down==0 or descentClear(bx,y,y+down) then
                                                    offer(bx,y+down,idx,"gap",
                                                        3.5+down*0.75+dist*0.4)
                                                end
                                                break
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                    if specialGoal and specialGoal.workerExterior and directPhysics
                        and not specialGoal.physicalOnly then
                        local limit=math.min(32,y-(specialGoal.bounds and specialGoal.bounds.minY or 0))
                        for up=3,limit do
                            local ny=y-up
                            if not open(x,ny) then break end
                            if stand(nx,ny)
                                and directSegment(x+.5,y+.999,x+.5,ny+.985)
                                and directSegment(x+.5,ny+.985,nx+.5,ny+.985) then
                                offer(nx,ny,idx,"jump",3+up*1.6)
                            end
                        end
                    end
                    -- Jump up to two tiles; verify takeoff and landing clearance.
                    for up=1,workerRise or 2 do
                        if not open(x,y-up) then break end
                        if open(x,y-up-1) and open(nx,y-up)
                            and (open(nx,y-up-1) or (workerJump
                                and farmBodyClear(nx+.5,y-up+.999,.005)))
                            and support(nx,y-up) then
                            offer(nx,y-up,idx,"jump",1.8+1.5*up)
                        end
                    end
                    -- Narrow stairs: standing clearance may be one tile; delay
                    -- horizontal movement until body rises (Zekio stair technique).
                    for up=1,2 do
                        if open(x,y-1) and (up==1 or open(x,y-2))
                            and open(nx,y-up) and support(nx,y-up)
                            and not (open(x,y-up-1) and open(nx,y-up-1)) then
                            offer(nx,y-up,idx,"stair",4+1.6*up)
                        end
                    end
                end

                -- Keep basic walk/jump routes, reduce expensive long arcs
                -- whenever both adjacent floor tiles are already traversable.
                if not (support(x-1,y) and support(x+1,y)) then
                for _,side in ipairs({-1,1}) do
                    for dist=2,5 do
                        local bx=x+side*dist
                        for dy=-2,3 do
                            local by=y+dy
                            if longArc(x,y,bx,by) then
                                offer(bx,by,idx,"longjump",
                                    3+dist*0.65+math.abs(dy)*0.65)
                            end
                        end
                    end
                end
                end
                expanded+=1
                -- Yield often so full-world route generation does not
                -- monopolize an entire render frame.
                if expanded%18==0 then
                    task.wait(0.025)
                end
            end
        end
        if not current() then return nil,"cancelled" end
        if not best then
            return nil,("no traversable route | harvest %d plant %d drop %d | visited %d"):format(
                counts.harvest,counts.plant,counts.drop,expanded)
        end
        local route={}
        local node=best
        while node~=start and #route<math.min(W*H,600) do
            local p=previous[node]
            if not p then return nil,"route reconstruction failed" end
            table.insert(route,1,{kind=edgeKind[node],fx=p%W,fy=math.floor(p/W),
                x=node%W,y=math.floor(node/W)})
            node=p
        end
        if node~=start then return nil,"route too long" end
        return route,goals[best],counts
    end
    function rotation.nearestTarget(kind)
        if kind=="harvest" then rotation.harvestSelectionPendingUntil=nil end
        local function choose()
            rotation.rowPlans=rotation.rowPlans or {}
            local plans=rotation.rowPlans
            local plan=plans[kind]
            if plan and (plan.fg~=world.fg or plan.seed~=seedId
                or plan.productionRow~=(env.ChliseHubDirtProduction and env.ChliseHubDirtProduction.row)) then
                plans[kind]=nil;plan=nil
            end
            if kind=="plant" and plan then
                local _,lowest=roamPath(ownRun,nil,{kind="nearest",work="plant",edges=true})
                if type(lowest)=="table" and lowest.ty>plan.row then
                    print("[AUTO FARM ROW RESET] plant | lower row",lowest.ty,"has work | was",plan.row)
                    plans[kind]=nil;plan=nil
                end
            end
            local _,goal=roamPath(ownRun,nil,{kind="nearest",work=kind,edges=true,
                row=plan and plan.row,dir=plan and plan.dir})
            if type(goal)~="table" and plan then
                if kind=="harvest" then rotation.harvestLastRow=plan.row end
                plans[kind]=nil;plan=nil
                _,goal=roamPath(ownRun,nil,{kind="nearest",work=kind,edges=true})
            end
            if type(goal)~="table" then return nil end
            if not plan and kind=="harvest" and rotation.harvestLastRow
                and goal.ty~=rotation.harvestLastRow and collectOn then
                local oldRow=rotation.harvestLastRow
                local fn=rawget(world,"dropList")
                local ok,list=pcall(function() return type(fn)=="function" and fn() or nil end)
                local waiting=false
                if ok and type(list)=="table" then
                    for _,d in pairs(list) do
                        if type(d)=="table" and type(d.y)=="number" and (tonumber(d.n) or 0)>0
                            and (d.id==seedId or d.id==(seedId and seedId-1))
                            and math.abs(math.floor(d.y)-oldRow)<=1
                            and _CHLHelpers.countItem(d.id)<200 then waiting=true;break end
                    end
                end
                if waiting then
                    rotation.rowLootHold=rotation.rowLootHold or os.clock()
                    local untilAt=rotation.rowLootHold+(tonumber(env.ChliseHubRowLootHold) or 2)
                    if os.clock()<untilAt then
                        rotation.harvestSelectionPendingUntil=untilAt
                        return nil
                    end
                end
                rotation.rowLootHold=nil
                rotation.harvestLastRow=nil
            end
            if not plan then
                plan={fg=world.fg,seed=seedId,row=goal.ty,
                    productionRow=env.ChliseHubDirtProduction and env.ChliseHubDirtProduction.row,
                    dir=goal.tx==goal.rowLo and 1 or -1}
                plans[kind]=plan
                print("[AUTO FARM ROW START]",kind,"| Y",plan.row,
                    "| remaining",goal.rowLo,"..",goal.rowHi,
                    "| start X",goal.tx,"| direction",plan.dir)
            end
            return goal
        end
        if kind=="drop" then
            local fn=rawget(world,"dropList")
            if type(fn)~="function" then return nil end
            local ok,drops=pcall(fn)
            if not ok or type(drops)~="table" then return nil end
            local locked=rotation.nearestDrop
            if locked then
                for _,d in pairs(drops) do
                    if type(d)=="table" and d.uid==locked and d.armed~=false
                        and not d.taking and not d.pending and not d.display
                        and (tonumber(d.n) or 0)>0 and not _CHLHelpers.isHiddenCollectDrop(d)
                        and not reservedAutoDropPile(d) and cropDrop(d)
                        and (d.id==112 or _CHLHelpers.countItem(d.id)<200)
                        and (touchCooldown[d.uid] or 0)<=os.clock()
                        and (roamCooldown["drop:"..d.uid] or 0)<=os.clock() then return d end
                end
            end
            rotation.nearestDrop=nil
            local goal=choose()
            if type(goal)~="table" then return nil end
            for _,d in pairs(drops) do
                if type(d)=="table" and d.uid==goal.uid then
                    rotation.nearestDrop=d.uid
                    return d
                end
            end
            return nil
        end
        return choose()
    end
    local function roamSteer(state,target,tolerance)
        local dx=target-state.x
        local vx=state.vx or 0
        local decel=state.grounded and (farmPhysics.DECEL or 48)
            or (farmPhysics.AIR_DECEL or 17)
        -- Predict stopping point, then brake with opposite input instead of
        -- merely releasing the key (air friction is too weak for that).
        local predicted=state.x+vx*math.abs(vx)/(2*math.max(1,decel))
        local residual=target-predicted
        local dir=0
        if math.abs(dx)>(tolerance or 0.10) or math.abs(vx)>0.38 then
            if math.abs(residual)>0.06 then
                dir=residual>0 and 1 or -1
            elseif math.abs(vx)>0.38 then
                dir=vx>0 and -1 or 1
            end
        end
        touchInput.left=dir<0
        touchInput.right=dir>0
    end
    local function groundedCheckpoint(run,row,x)
        directRestore()
        touchRelease()
        local since=os.clock()
        local stableAt=nil
        while touchLive(run) and os.clock()-since<1.2 do
            local state,px,py=touchPosition()
            if not state or state.dead then return false end
            if state.grounded and (row==nil or py==row)
                and (x==nil or px==x) and math.abs(state.vy or 0)<0.1
                and math.abs(state.vx or 0)<0.45 then
                stableAt=stableAt or os.clock()
                if os.clock()-stableAt>=0.12 then return true end
            else
                stableAt=nil
            end
            task.wait(0.03)
        end
        return false
    end
    local function velocityRise(e,run)
        local p=directPhysics
        local tx,ty=e.x+0.5,e.y+0.985
        local sx,sy=p.px,p.py
        local moved=false
        touchRelease()
        if directSegment(sx,sy,sx,ty) and directSegment(sx,ty,tx,ty) then
            moved=directMoveTo(sx,ty,run,8,false,nil,true,"y")
            if moved and touchLive(run) then
                moved=directMoveTo(tx,p.py,run,8,false,nil,true,"x")
            else
                moved=false
            end
        end
        directRestore()
        touchRelease()
        if not moved then return false end
        local landedAt=os.clock()
        while touchLive(run) and os.clock()-landedAt<1.2 do
            local state,x,y=touchPosition()
            if not state or state.dead then return false end
            if state.grounded then
                return x==e.x and y==e.y and math.abs(state.x-tx)<=0.18
            end
            task.wait(0.03)
        end
        return false
    end
    local function velocityGap(e,run)
        if not standable(e.fx,e.fy) or not standable(e.x,e.y) then return false end
        local p=directPhysics
        if e.y>e.fy and not directSegment(e.x+0.5,p.py,e.x+0.5,e.y+0.999) then return false end
        if not directSegment(p.px,p.py,e.x+0.5,p.py) then return false end
        touchRelease()
        local moved=directMoveTo(e.x+0.5,p.py,run,5,false,nil,true,"x")
        directRestore()
        touchRelease()
        if not moved then return false end
        local descentAt=os.clock()
        local deadline=descentAt+1.5
        while touchLive(run) and os.clock()<deadline do
            local state,x,y=touchPosition()
            if not state or state.dead then return false end
            if state.grounded then
                if x==e.x and y==e.y then return true end
                -- The last horizontal frame can still report the old floor contact.
                if y>e.fy or os.clock()-descentAt>0.25 then return false end
            end
            task.wait(0.03)
        end
        return false
    end
    local function roamStepExec(e,run,physicalOnly,travelOnly,workerNativeJump)
        if not touchLive(run) then return false end
        if travelOnly then restoreHarvestSpeed() end
        local state,x,y=touchPosition()
        if not state or x~=e.fx or y~=e.fy or state.grounded==false then return false end
        if directPhysics and not physicalOnly and e.y<e.fy then
            return velocityRise(e,run)
        end
        if directPhysics and not physicalOnly and e.y>=e.fy
            and (e.kind=="walkGap" or e.kind=="gap" or e.kind=="longjump") then
            return velocityGap(e,run)
        end
        directRestore()
        if e.kind=="walk" then
            return standable(e.x,e.y)
                and touchMoveTo(e.x+0.5,e.y,run,
                    math.min(9,1.8+math.abs(e.x-e.fx)*0.35),travelOnly)
        elseif e.kind=="walkGap" then
            -- Traverse a one-tile hole without jump. If the avatar falls
            -- more than one row, abort and let the planner choose a jump.
            if not standable(e.x,e.y) or not clearAir(e.fx+(e.x>e.fx and 1 or -1),e.fy)
                then return false end
            local startedGap=os.clock()
            local direction=e.x>e.fx and 1 or -1
            while touchLive(run) and os.clock()-startedGap<2.8 do
                local state,px,py=touchPosition()
                if not state or py>e.fy+1 then break end
                touchInput.left=direction<0
                touchInput.right=direction>0
                touchInput.jump=false
                if px==e.x and py==e.y and state.grounded then
                    touchRelease()
                    return true
                end
                task.wait(0.04)
            end
            touchRelease()
            return false
        end
        -- Align the character at a stable takeoff point inside its source
        -- tile. Only jump after horizontal drift has settled.
        local alignFailWhy=""
        local function alignTakeoff(target,sourceY,timeout)
            if workerNativeJump then
                local align=(function()
return function(a,target,row,timeout)
 local start=a.now();local direction
 local function release()a.input.left=false;a.input.right=false end
 release()
 while a.live()and a.now()-start<(timeout or 2.7)do
  local s,x,y=a.state()
  if not s or not s.grounded or y~=row or x~=math.floor(target)then release();return false end
  local vx=s.vx or 0
  local offset=target-s.x
  local predicted=offset-vx*math.abs(vx)/(2*math.max(1,a.decel or 48))
  if math.abs(offset)<=.18 and math.abs(vx)<=.6 and a.clear(s.x,s.y,.015)then release();return true end
  local dir=0
  if math.abs(predicted)>.14 then
   local wanted=predicted>0 and 1 or -1
   if not direction then direction=wanted end
   if wanted==direction then dir=wanted end
  end
  -- Coast under native friction instead of reversing at each small overshoot.
  a.input.left=dir<0;a.input.right=dir>0
  a.wait(.025)
 end
 release();return false
end

                end)()
                return align({state=touchPosition,live=function()return touchLive(run)end,
                    now=os.clock,wait=task.wait,input=touchInput,decel=farmPhysics.DECEL,
                    clear=farmBodyClear},target,sourceY,timeout)
            end
            local ready,_,readyY=touchPosition()
            if ready and ready.grounded and readyY==sourceY
                and math.abs(ready.x-target)<=0.11
                and math.abs(ready.vx or 0)<=0.45 then return true end
            local since=os.clock()
            local stableSince=nil
            local lastX=nil
            local stillSince=since
            while touchLive(run) and os.clock()-since<(timeout or 2.5) do
                local p,px,py=touchPosition()
                if not p or not p.grounded or py~=sourceY then
                    alignFailWhy=("%s | x %.2f row %s want row %s grounded %s"):format(
                        not p and "no state" or (py~=sourceY and "wrong row" or "airborne"),
                        p and p.x or -1,tostring(py),tostring(sourceY),tostring(p and p.grounded))
                    break
                end
                alignFailWhy=("timeout | x %.2f target %.2f vx %.2f"):format(p.x,target,p.vx or 0)
                local dx=target-p.x
                local vx=p.vx or 0
                -- Native physics: DECEL=48, ACCEL=36. To stop at the
                -- CENTER we must brake before arriving, not only check
                -- that math.floor(x) already equals the intended tile.
                local decel=math.max(1,farmPhysics.DECEL or 48)
                local brakingDistance=vx*math.abs(vx)/(2*decel)
                local predicted=dx-brakingDistance
                local centered=math.abs(dx)<=0.11
                    and math.abs(vx)<=0.45
                if centered then
                    touchInput.left=false
                    touchInput.right=false
                    stableSince=stableSince or os.clock()
                    if os.clock()-stableSince>=0.07 then
                        local final,fx,fy=touchPosition()
                        if final and final.grounded and fy==sourceY
                            and math.abs(final.x-target)<=0.11
                            and math.abs(final.vx or 0)<=0.45 then
                            touchRelease()
                            return true
                        end
                        stableSince=nil
                    end
                else
                    stableSince=nil
                    local dir=0
                    if math.abs(predicted)>0.12 then
                        dir=predicted>0 and 1 or -1
                    elseif math.abs(vx)>0.55 then
                        dir=vx>0 and -1 or 1
                    elseif math.abs(dx)>0.16 then
                        dir=dx>0 and 1 or -1
                    end
                    touchInput.left=dir<0
                    touchInput.right=dir>0
                end
                if not lastX or math.abs(p.x-lastX)>0.012 then
                    stillSince=os.clock()
                elseif os.clock()-stillSince>0.95 and math.abs(dx)>0.20 then
                    break
                end
                lastX=p.x
                task.wait(0.025)
            end
            touchRelease()
            return false
        end
        local started=os.clock()
        if e.kind=="jump" then
            if not standable(e.x,e.y) or not clearAir(e.fx,e.fy-1)
                or (not clearAir(e.x,e.y-1) and not (workerNativeJump
                    and farmBodyClear(e.x+.5,e.y+.999,.005))) then return false end
            local dy=e.fy-e.y
            local direction=e.x==e.fx and 0 or (e.x>e.fx and 1 or -1)
            -- Use actual destination ledge height, not a fixed timing offset.
            -- Keep an achievable margin while checking real collider ahead.
            local requiredFeet=e.y+1-0.020
            local jumpCap=workerNativeJump
                and _CHLHelpers.workerJump.capability(directPhysics,db,farmPhysics)
            local maxRise=jumpCap and jumpCap.rise or farmPhysics.JUMP*farmPhysics.JUMP/
                (2*math.max(1,farmPhysics.GRAV))
            if (dy>2 and not workerNativeJump) or dy+0.07>maxRise then
                print("[AUTO FARM JUMP IMPOSSIBLE] rise",dy,
                    "| max",maxRise,"|",e.fx,e.fy,"->",e.x,e.y)
                return false
            end
            -- Re-attempt from the SAME ledge with alternate takeoff and
            -- steering timings. Do not immediately discard a route just
            -- because the avatar hit the ceiling on the first attempt.
            for attempt=1,3 do
                if not touchLive(run) then return false end
                local state,px,py=touchPosition()
                if not state then return false end
                if px==e.x and py==e.y and state.grounded then
                    touchRelease()
                    return true
                end
                if px~=e.fx or py~=e.fy or state.grounded==false then
                    touchRelease()
                    return false
                end
                -- All attempts start at the CENTER of the source tile.
                -- Varying offsets moved the body toward the collision edge.
                local takeoff=e.fx+0.5
                if not alignTakeoff(takeoff,e.fy,2.7) then
                    -- If the ledge still has our character, try a different
                    -- takeoff instead of blacklisting it instantly.
                    touchRelease()
                else
                    touchRelease()
                    -- Don't add an unobserved delay here: momentum can
                    -- drift after alignment. Verify actual native position.
                    local aligned=touchPosition()
                    if not touchLive(run) or not aligned or not aligned.grounded
                        or math.abs(aligned.x-takeoff)>(workerNativeJump and .18 or .11)
                        or math.abs(aligned.vx or 0)>0.60 then
                        print("[AUTO FARM JUMP ALIGN DRIFT]",e.fx,e.fy,
                            aligned and aligned.x,aligned and aligned.vx)
                        return false
                    end
                    touchInput.jump=true
                    local t0=os.clock()
                    local airborne=false
                    local landedAtSource=false
                    local lastRise=os.clock()
                    local lastHeight=nil
                    local blockedSince=nil
                    local releaseY=requiredFeet-0.20
                    local airJump=jumpCap and _CHLHelpers.workerJump.begin(jumpCap,
                        directPhysics and directPhysics.airJumped or 0)
                    while touchLive(run) and os.clock()-t0<2.1+(jumpCap and jumpCap.air*.85 or 0) do
                        local s,ax,ay=touchPosition()
                        if not s then break end
                        if s.grounded==false then airborne=true end
                        local rising=(s.vy or 0)<-0.15
                        local jumpPending=false
                        if airJump then
                            jumpPending=_CHLHelpers.workerJump.update(airJump,s,os.clock(),
                                touchInput,requiredFeet,directPhysics and directPhysics.airJumped or 0)
                        elseif airborne and (s.y<=releaseY or not rising) then
                            touchInput.jump=false
                        end
                        -- Check predicted next horizontal position using
                        -- measured native body size and horizontal velocity.
                        local lookahead=math.max(0.16,
                            math.min(0.35,math.abs(s.vx or 0)*0.045+0.11))
                        local clearAhead=farmBodyClear(
                            s.x+direction*lookahead,s.y,0.03)
                        local feetReady=s.y<=requiredFeet
                        local startedRising=airborne and aligned.y-s.y>=0.10
                        if startedRising then
                            -- Allow lateral input into a ledge while ascending.
                            -- Native collision handles walls; the old gate
                            -- suppressed both directions for the entire jump.
                            local targetX=e.x+0.5
                            if math.abs(targetX-s.x)>0.18 and
                                (targetX-s.x)*direction>0 then
                                touchInput.left=direction<0
                                touchInput.right=direction>0
                            else
                                roamSteer(s,targetX,0.08)
                            end
                            if feetReady and clearAhead then blockedSince=nil end
                        else
                            touchInput.left=false
                            touchInput.right=false
                        end
                        if airborne and not clearAhead then
                            blockedSince=blockedSince or os.clock()
                        end
                        if lastHeight==nil or s.y<lastHeight-0.05 then
                            lastRise=os.clock()
                            lastHeight=s.y
                        end
                        if airborne and not jumpPending and
                            ((not feetReady and not rising
                                and os.clock()-t0>1.1)
                            or (blockedSince and os.clock()-blockedSince>0.75
                                and not rising)) then
                            print("[AUTO FARM JUMP BLOCKED] ledge clearance",
                                ax,ay,"| feet",s.y,"required",requiredFeet,
                                "| max rise",maxRise,"| target",e.x,e.y)
                            break
                        end
                        if airborne and s.grounded then
                            touchRelease()
                            if ay==e.y and math.abs(ax-e.x)<=1 then
                                if ax==e.x and math.abs(s.x-(e.x+0.5))<=0.18 then return true end
                                return touchMoveTo(e.x+0.5,e.y,run,1.4,travelOnly)
                            end
                            if ax==e.fx and ay==e.fy then
                                landedAtSource=true
                            else
                                return false -- Different landing: replan from actual position
                            end
                            break
                        end
                        if not airborne and os.clock()-t0>0.42 then break end
                        task.wait(0.04)
                    end
                    touchRelease()
                    local current,cx,cy=touchPosition()
                    if current and current.grounded and cx==e.x and cy==e.y then
                        return true
                    end
                    if current and (not current.grounded or cx~=e.fx or cy~=e.fy) then
                        return false
                    end
                    print("[AUTO FARM JUMP RETRY]",attempt,"/3 |",e.fx,e.fy,
                        "->",e.x,e.y,
                        landedAtSource and "hit / landed at source" or "no takeoff")
                end
                task.wait(0.10)
            end
            touchRelease()
            return false

        elseif e.kind=="longjump" then
            if not standable(e.x,e.y) or not standable(e.fx,e.fy) then return false end
            local direction=e.x>e.fx and 1 or -1
            local distance=math.abs(e.x-e.fx)
            local rise=e.fy-e.y
            if distance<2 or distance>5 or rise>2 or rise < -3 then return false end
            -- Long jumps need airtime; start within the safe edge using HW.
            local edgeInset=math.max(0,0.5-farmPhysics.HW-0.055)
            local takeoff=e.fx+0.5+direction*math.min(0.14,edgeInset)
            if not alignTakeoff(takeoff,e.fy,2.7) then
                print("[AUTO FARM JUMP ALIGN FAILED] longjump",e.fx,e.fy)
                return false
            end
            local startState=touchPosition()
            if not startState or not startState.grounded then return false end
            local target=e.x+0.5
            local airborne=false
            local startY=startState.y
            touchInput.jump=true
            local t0=os.clock()
            local lastX=startState.x
            local lastProgress=t0
            while touchLive(run) and os.clock()-t0<2.6 do
                local p,x,y=touchPosition()
                if not p or p.dead then break end
                if not p.grounded then airborne=true end
                if airborne then
                    -- Air acceleration needs time, so start steering early
                    -- if the full character collider has room in front.
                    local probe=p.x+direction*math.max(0.12,
                        math.min(0.28,math.abs(p.vx or 0)*0.04+0.12))
                    if startY-p.y>=0.10
                        and farmBodyClear(probe,p.y,0.02) then
                        roamSteer(p,target,0.09)
                    else
                        touchInput.left=false
                        touchInput.right=false
                    end
                    if (p.vy or 0)>=0 then touchInput.jump=false end
                    if p.grounded then
                        touchRelease()
                        if x==e.x and y==e.y then return true end
                        print("[AUTO FARM JUMP REPATH] longjump landed",x,y,
                            "expected",e.x,e.y)
                        return false
                    end
                else
                    touchInput.left=false
                    touchInput.right=false
                    if os.clock()-t0>0.6 then break end
                end
                if math.abs(p.x-lastX)>0.035 then
                    lastX=p.x
                    lastProgress=os.clock()
                elseif airborne and startY-p.y>=0.85
                    and os.clock()-lastProgress>0.65 then
                    print("[AUTO FARM JUMP BLOCKED] longjump",e.fx,e.fy,
                        "->",e.x,e.y)
                    break
                end
                task.wait(0.025)
            end
            touchRelease()
            return false

        elseif e.kind=="fall" then
            if e.y<=e.fy or e.x==e.fx or not standable(e.x,e.y) then return false end
            -- Walk off the ledge with existing momentum; platform descent uses an edge.
            for ty=e.fy,e.y do
                if not farmBodyClear(e.x+0.5,ty+0.999,0.035) then
                    print("[AUTO FARM FALL BLOCKED] body column",e.x,ty)
                    return false
                end
            end
            -- Only the horizontal approach to the open shaft uses velocity.
            -- The vertical fall below remains under native gravity.
            if directPhysics and not physicalOnly then
                local px,py=directPhysics.px,directPhysics.py
                if directSegment(px,py,e.x+0.5,py) then
                    local crossed=directMoveTo(e.x+0.5,py,run,4,false,nil,true,"x")
                    directRestore()
                    touchRelease()
                    if not crossed then return false end
                end
            end
            local direction=e.x>e.fx and 1 or -1
            local edgeX=e.fx+0.5+direction*(0.5+farmPhysics.HW+0.045)
            local airborne=false
            local started=os.clock()
            local lastY,lastDropAt=nil,started
            local limit=math.min(12,3.8+(e.y-e.fy)*0.4)
            touchInput.jump=false
            touchInput.down=false
            while touchLive(run) and os.clock()-started<limit do
                local state,px,py=touchPosition()
                if not state or state.dead then break end
                if state.grounded and px==e.x and py==e.y then
                    touchRelease()
                    return true
                end
                if not farmBodyClear(e.x+0.5,state.y,0.025) then break end
                if not state.grounded then airborne=true end
                if state.grounded and not airborne and (state.x-edgeX)*direction<0 then
                    touchInput.left=direction<0
                    touchInput.right=direction>0
                else
                    roamSteer(state,e.x+0.5,0.065)
                end
                if lastY==nil or state.y>lastY+0.06 then
                    lastY=state.y
                    lastDropAt=os.clock()
                end
                if airborne and state.grounded and py>e.fy then
                    print("[AUTO FARM FALL REPATH] landed",px,py,"expected",e.x,e.y)
                    break
                end
                if os.clock()-lastDropAt>1.25 then break end
                task.wait(0.035)
            end
            touchRelease()
            local landed,lx,ly=touchPosition()
            return landed and landed.grounded and lx==e.x and ly==e.y or false
        elseif e.kind=="gap" then
            if not standable(e.fx,e.fy) or not standable(e.x,e.y)
                or not clearAir(e.fx,e.fy-1) or not clearAir(e.x,e.y-1)
                then return false end
            local direction=e.x>e.fx and 1 or -1
            -- Hole takeoff: near the edge but inside the supported tile
            -- (measured HW=0.3, with 0.055 safety clearance).
            local edgeInset=math.max(0,0.5-farmPhysics.HW-0.055)
            local takeoff=e.fx+0.5+direction*math.min(0.14,edgeInset)
            if not farmBodyClear(takeoff,e.fy+0.999,0.025)
                or not alignTakeoff(takeoff,e.fy,2.7) then
                print("[AUTO FARM JUMP ALIGN FAILED] gap",e.fx,e.fy)
                return false
            end
            local startState=touchPosition()
            if not startState or not startState.grounded
                or math.abs(startState.x-takeoff)>0.065
                or math.abs(startState.vx or 0)>0.35 then return false end
            local startY=startState.y
            local target=e.x+0.5
            local airborne=false
            touchInput.jump=true
            touchInput.left=direction<0
            touchInput.right=direction>0
            print("[AUTO FARM GAP TAKEOFF]",e.fx,e.fy,"->",e.x,e.y,
                "| x",startState.x,"| vx",startState.vx,"| target",takeoff)
            local t0=os.clock()
            local lastX=startState.x
            local lastProgress=t0
            while touchLive(run) and os.clock()-t0<2.8 do
                local p,px,py=touchPosition()
                if not p then break end
                if not p.grounded then airborne=true end
                if airborne then
                    local lookahead=math.max(0.12,
                        math.min(0.32,math.abs(p.vx or 0)*0.04+0.12))
                    local forwardOpen=farmBodyClear(
                        p.x+direction*lookahead,p.y,0.02)
                    if forwardOpen then
                        roamSteer(p,target,0.10)
                    else
                        touchInput.left=false
                        touchInput.right=false
                        if (p.vy or 0)>=0 then
                            print("[AUTO FARM GAP BLOCKED] collider",px,py,
                                "->",e.x,e.y)
                            break
                        end
                    end
                    if (p.vy or 0)>=0 then touchInput.jump=false end
                    if p.grounded then
                        touchRelease()
                        if px==e.x and py==e.y then
                            return touchMoveTo(e.x+0.5,e.y,run,1.3,travelOnly)
                        end
                        print("[AUTO FARM JUMP REPATH] gap landed",px,py,
                            "expected",e.x,e.y,"x",p.x,"vx",p.vx)
                        return false
                    end
                elseif os.clock()-t0>0.25 then
                    print("[AUTO FARM GAP NO JUMP]",e.fx,e.fy,"x",p.x)
                    break
                end
                if math.abs(p.x-lastX)>0.035 then
                    lastX=p.x
                    lastProgress=os.clock()
                elseif airborne and startY-p.y>=0.10
                    and os.clock()-lastProgress>0.65 then
                    print("[AUTO FARM JUMP BLOCKED] gap",e.fx,e.fy,
                        "->",e.x,e.y)
                    break
                end
                task.wait(0.035)
            end
            touchRelease()
            return false
        elseif e.kind=="stair" then
            -- V4: stop horizontal drift before takeoff, delay crossing until
            -- feet clear the destination ledge and full body fits.
            local direction=e.x>e.fx and 1 or -1
            local maxRise=farmPhysics.JUMP*farmPhysics.JUMP/
                (2*math.max(1,farmPhysics.GRAV))
            if e.fy-e.y>2 or e.fy-e.y+0.07>maxRise then
                print("[AUTO FARM STAIR IMPOSSIBLE]",e.fx,e.fy,"->",e.x,e.y)
                return false
            end
            local hug=e.fx+0.5+direction*0.06
            -- At the measured apex, feet can clear a ledge with a small
            -- 0.015-tile margin. The previous 0.07 margin rejected valid
            -- two-tile climbs (logged feet 10.95-10.99 vs gate 10.93).
            local feetGate=e.y+1-0.015
            for attempt=1,2 do
                if not touchLive(run) then break end
                if not alignTakeoff(hug,e.fy,3.0) then
                    print("[AUTO FARM STAIR ALIGN FAILED]",e.fx,e.fy,"->",e.x,e.y,"|",alignFailWhy)
                    break
                end
                local start=touchPosition()
                if not start or not start.grounded
                    or math.abs(start.vx or 0)>0.60 then break end
                touchInput.jump=true
                local startedJump=os.clock()
                local airborne=false
                local landed=nil
                local noRiseAt=startedJump
                local lastY=start.y
                while touchLive(run) and os.clock()-startedJump<2.25 do
                    local s,px,py=touchPosition()
                    if not s then break end
                    if s.grounded==false then airborne=true end
                    if s.y<lastY-0.035 then
                        noRiseAt=os.clock()
                        lastY=s.y
                    end
                    local rising=(s.vy or 0)<-0.10
                    if airborne and (s.y<=feetGate or not rising) then
                        touchInput.jump=false
                    end
                    -- V4.1: lateral steering DURING the jump, not merely a
                    -- vertical jump followed by walking. First verify the
                    -- complete collider ahead will fit, then accelerate toward
                    -- the ledge and counter-steer before overshooting.
                    -- V4.2: prime lateral movement DURING ASCENT.
                    -- Old logic required the feet to pass a strict gate and
                    -- probed 0.4 tiles ahead; the wall made that probe fail
                    -- throughout the entire jump, so it stayed vertical.
                    -- Take micro-steps toward the wall while rising, then
                    -- steer toward the destination once collision allows it.
                    local goal=e.x+0.5
                    local probeX=s.x+direction*0.085
                    local room=airborne and farmBodyClear(probeX,s.y,0.005)
                    local nearGoal=math.abs(goal-s.x)<0.15
                    -- At a two-tile stair, the wall occupies the probe until
                    -- almost the apex. Waiting for room wastes the short
                    -- horizontal-air-control window. Hold direction into the
                    -- native collision wall as soon as takeoff rises; physics
                    -- will permit lateral motion once the feet are high enough.
                    local steerNow=airborne and (start.y-s.y)>=0.10
                    if steerNow and not nearGoal then
                        local vx=s.vx or 0
                        local brake=farmPhysics.AIR_DECEL or 17
                        local projected=s.x+vx*math.abs(vx)/
                            (2*math.max(1,brake))
                        if (goal-projected)*direction>0.10 then
                            touchInput.left=direction<0
                            touchInput.right=direction>0
                        else
                            roamSteer(s,goal,0.075)
                        end
                    elseif steerNow and nearGoal then
                        roamSteer(s,goal,0.075)
                    else
                        touchInput.left=false
                        touchInput.right=false
                    end
                    if airborne and s.grounded then
                        landed={x=px,y=py}
                        break
                    end
                    if airborne and not rising and not room
                        and os.clock()-noRiseAt>0.30 then
                        print("[AUTO FARM STAIR BLOCKED]",px,py,
                            "| feet",s.y,"required",feetGate,
                            "| x",s.x,"vx",s.vx,
                            "| probe",probeX,"room",room)
                        break
                    end
                    if not airborne and os.clock()-startedJump>0.50 then break end
                    task.wait(0.035)
                end
                touchRelease()
                if landed and landed.y==e.y
                    and math.abs(landed.x-e.x)<=1 then
                    if landed.x==e.x then return true end
                    return touchMoveTo(e.x+0.5,e.y,run,1.6,travelOnly)
                end
                -- The player may have moved to a different tile; replan there
                -- instead of forcing another jump based on stale coordinates.
                if not landed or landed.x~=e.fx or landed.y~=e.fy then break end
            end
        end
        touchRelease()
        return false
    end
    -- Keep direction held across the whole safe corridor. The movement
    -- hook plants/punches WHILE walking, so no stop at every individual tile.
    -- Navigation takes over for holes, ledges, stairs and vertical travel.
    local function confirmFirstPlant(run,target)
        if plantSweep.firstConfirmedRow==target.y then return true end
        local state,x,y=touchPosition()
        if not state or not state.grounded or y~=target.y or math.abs(target.x-x)>1 then return false end
        local hooked=touchHook()
        if not hooked then return false end
        plantSweep.firstTarget={x=target.x,y=target.y,key=target.key or target.y*world.w+target.x}
        directRestore()
        plantSweep.firstStableAt=nil
        local confirmed=false
        local deadline=os.clock()+4
        while touchLive(run) and os.clock()<deadline do
            touchRelease()
            local current,_,row=touchPosition()
            if not current or not current.grounded or row~=target.y then break end
            moveFarmAction(run,false)
            if plantSweep.firstTarget and plantSweep.deferredLoot and plantSweep.deferredLoot[plantSweep.firstTarget.key] then break end
            if _CHLHelpers.tileAt("fg",target.x,target.y)==seedId then
                plantSweep.firstConfirmedRow=target.y
                confirmed=true
                break
            end
            task.wait(0.03)
        end
        plantSweep.firstTarget=nil
        if not confirmed then plantSweep.firstConfirmedRow=nil end
        touchUnhook()
        return confirmed
    end
    local function farmStraightSweep(run,plantTarget)
        if not roamOn or not alive() or ownRun~=run or dropPause or guardPaused
            or running or breakRunning then return false end
        local state,x,y=touchPosition()
        if not state or not state.grounded then return false end
        local target=phase=="plant" and plantTarget
            or (phase=="harvest" and orderedHarvestTarget())
        if not target or target.y~=y then return false end
        if phase=="plant" and not confirmFirstPlant(run,target) then return false end
        if target.x==x then return false end
        local dir=target.x>x and 1 or -1
        for xx=x+dir,target.x,dir do
            if not touchGround(xx,y) then return false end
        end
        if phase=="plant" and env.ChliseHubPlantLane~=false then
            local last=target.x
            local xx=target.x+dir
            while xx>=0 and xx<world.w and touchGround(xx,y) do
                if plantSpot(xx,y,true) then last=xx end
                xx+=dir
            end
            if last~=target.x then target={x=last,y=y,key=y*world.w+last} end
        end
        if not touchHook() then return false end
        if phase=="harvest" then tractor.equip();useHarvestSpeed() end
        local moved=touchMoveTo(target.x+0.5,y,run,
            math.min(55,3+math.abs(target.x-x)*0.65))
        if phase=="harvest" then
            restoreHarvestSpeed()
            tractor.unequip("nearest target reached")
        end
        touchUnhook()
        return moved
    end
    local harvestUnreachableUntil=0
    local function roamStep(run,plantTarget,specialGoal)
        if not specialGoal and phase=="plant" and plantTarget
            and plantSweep.inflight[plantTarget.key or plantTarget.y*world.w+plantTarget.x] then
            return false,"plant-confirm-wait"
        end
        if not specialGoal and phase=="harvest"
            and os.clock()<(rotation.harvestSelectionPendingUntil or 0) then
            return false,"harvest-selection-wait"
        end
        if not specialGoal and phase=="collect" then
            local d=rotation.nearestTarget("drop")
            if not d then return false,"empty" end
            specialGoal={kind="drop",x=math.floor(d.x),y=math.floor(d.y),uid=d.uid}
        end
        -- Refill/return has a verified exact destination: prioritize its
        -- retry over ordinary Farm path discovery, without busy polling.
        local trip=specialGoal and (specialGoal.kind=="refill"
            or specialGoal.kind=="return")
        local retryWindow=trip and 0.22 or (rotation.enabled and 0.95 or 1.05)
        if not roamOn or os.clock()-roamLast<retryWindow then
            return false,"cooldown"
        end
        roamLast=os.clock()
        local ok,reason=touchHook()
        if not ok then
            if os.clock()-touchLast>5 then
                touchLast=os.clock()
                print("[AUTO FARM ROAM] Movement blocked:",reason)
            end
            return false,"busy"
        end
        if not groundedCheckpoint(run) then
            touchUnhook()
            return false,"not-grounded"
        end
        -- Recenter onto existing support when the collider straddles a platform lip.
        local lip,lx,ly=touchPosition()
        if lip and lip.grounded and not touchGround(lx,ly) then
            local centered=false
            for _,nx in ipairs({lx-1,lx+1}) do
                if touchGround(nx,ly) and directSegment(lip.x,lip.y,nx+0.5,ly+0.999) then
                    centered=touchMoveTo(nx+0.5,ly,run,1.6)
                        and groundedCheckpoint(run,ly,nx)
                    break
                end
            end
            if not centered then
                touchUnhook()
                return false,"unsupported-start"
            end
        end
        local route,target,counts=roamPath(run,plantTarget,specialGoal)
        if route and #route==0 and type(target)=="table" then
            -- Already at a safe work position; let native confirmation settle.
            if target.kind=="plant" then
                confirmFirstPlant(run,{x=target.tx,y=target.ty,key=target.ty*world.w+target.tx})
                moveFarmAction(run,false)
            elseif target.kind=="harvest" then
                moveFarmAction(run,false)
            elseif target.kind=="drop" then
                touchOne(run)
            end
            touchUnhook()
            return true,"arrived"
        end
        if not route or not target then
            touchUnhook()
            if phase=="harvest" and not specialGoal
                and os.clock()<(rotation.harvestSelectionPendingUntil or 0) then
                roamLast=os.clock()-retryWindow+.15
                return false,"harvest-selection-wait"
            end
            -- An empty Plant route is a normal no-work check. Retry in about
            -- one second; keep longer cooldown for other path searches.
            roamLast=os.clock()+
                ((trip and 0.45) or (phase=="plant" and 0 or 2.3))
            if os.clock()-touchLast>5 then
                touchLast=os.clock()
                print("[AUTO FARM WORLD]",phase,"Scan:",tostring(target or "unknown"),
                    "| world",world.w,world.h)
            end
            if type(target)=="string" and target:find("no traversable route",1,true) then
                for _,untilAt in pairs(failedEdges) do
                    if untilAt>os.clock() then return false,"path-wait" end
                end
            end
            if phase=="harvest" and type(target)=="string"
                and (target:find("no standable goals",1,true)
                    or target:find("no traversable route",1,true)) then
                harvestUnreachableUntil=os.clock()+18
            end
            if type(target)=="string" and
                (target:find("no standable goals",1,true)
                or target:find("no traversable route",1,true)) then
                if specialGoal and specialGoal.workerNativeJump then
                    return false,"worker-no-route: "..target
                end
                return false,"empty"
            end
            return false,"unavailable"
        end
        print(specialGoal and specialGoal.bounds and "[AUTO FARM WORLD] LOCAL ROUTE | selected seed"
            or "[AUTO FARM WORLD] ROUTE | selected seed",seedId or "-",
            "| selected trees",counts.selected,"| all trees",counts.trees,
            "| harvest ready",counts.harvest,"plant",counts.plant,
            "drop",counts.drop,"| tree map",treeData~=nil)
        print("[AUTO FARM ROAM] Phase",phase,"| goal",target.kind,target.tx,target.ty,
            "| route",#route,"steps | world",world.w,world.h)
        local success=true
        local _,startX,startY=touchPosition()
        -- Use the same goal predicate during both physical and direct
        -- navigation, so neither keeps chasing a finished crop.
        local function stillNeeded()
            if target.kind=="harvest" then
                return harvestOn and readyTree(target.tx,target.ty)
            elseif target.kind=="return" then
                -- Every Rotation travel mode (incl. goSeed) and the
                -- standalone directTest keep a return goal alive.
                return (refill~=nil and refill.mode=="return")
                    or (rotation.enabled and (rotation.mode=="goBreak"
                        or rotation.mode=="goHome" or rotation.mode=="goSeed"
                        or rotation.mode=="goBlock"))
                    or env.ChliseHubDirectTestRun~=nil
                    or (env.ChliseHubBuilderTravel and env.ChliseHubBuilderTravel.live())
            elseif target.kind=="refill" then
                local uid=tonumber(target.key:match(":(%d+)$"))
                return refill~=nil and uid and touchDropPresent({uid=uid})
            elseif target.kind=="plant" then
                return plantOn and seedId and _CHLHelpers.countItem(seedId)>0
                    and plantSpot(target.tx,target.ty,true)
            end
            local uid=tonumber(target.key:match(":(%d+)$"))
            return collectOn and uid and touchDropPresent({uid=uid})
        end
        print("[AUTO FARM GROUNDED ROUTE]",target.kind,"| steps",#route,"| continuous walk; native descent")
        local i=1
        while i<=#route do
            if not touchLive(run) or not roamOn then
                success=false
                break
            end
            local e=route[i]
            if not stillNeeded() then
                -- Farming actions can complete the intended target while
                -- traversing the route. This is success, NOT a broken edge.
                print("[AUTO FARM ROAM] Goal completed during movement; replan")
                success=true
                break
            end
            -- Merge continuous straight walking steps into one movement.
            -- This avoids braking/accelerating at EVERY individual tile.
            local last=i
            if e.kind=="walk" then
                local direction=e.x-e.fx
                while last<#route do
                    local n=route[last+1]
                    local p=route[last]
                    if not n or n.kind~="walk" or n.y~=e.y
                        or n.fy~=e.y or n.fx~=p.x
                        or n.x-n.fx~=direction then break end
                    last+=1
                end
            end
            local okStep
            if last>i then
                local targetStep=route[last]
                okStep=touchMoveTo(targetStep.x+0.5,targetStep.y,run,
                    math.min(60,2+0.45*math.abs(targetStep.x-e.fx)),
                    target.kind=="harvest" and target.ty~=targetStep.y)
            else
                okStep=roamStepExec(e,run,specialGoal and specialGoal.physicalOnly,target.kind=="harvest" and target.ty~=e.y,
                    specialGoal and specialGoal.workerNativeJump)
            end
            if not okStep and
                (e.kind=="jump" or e.kind=="stair" or e.kind=="fall"
                    or e.kind=="gap" or e.kind=="longjump") then
                -- Observe a short landing settle before rejecting an edge.
                touchRelease()
                local settleAt=os.clock()
                local dest=(last>i) and route[last] or e
                while touchLive(run) and os.clock()-settleAt<0.22 do
                    local live,lx,ly=touchPosition()
                    if live and live.grounded
                        and lx==dest.x and ly==dest.y then
                        okStep=true
                        print("[AUTO FARM NAV] Landing confirmed",e.kind,lx,ly)
                        break
                    end
                    task.wait(0.035)
                end
            end
            if okStep and last==#route then
                local dest=route[last]
                okStep=groundedCheckpoint(run,dest.y,dest.x)
            end
            if not okStep and phase=="harvest" and rotation.enabled
                and rotation.mode=="farm" and rotation.harvestFull() then
                touchUnhook()
                return false,"capacity"
            end
            if not okStep then
                success=false
                local _,actualX,actualY=touchPosition()
                local fromX,fromY=e.fx,e.fy
                if last>i and actualX and actualY and actualY==e.fy then
                    fromX,fromY=actualX,actualY
                end
                local direction=e.x>e.fx and 1 or -1
                local toX=(last>i) and (fromX+direction) or e.x
                local toY=(last>i) and fromY or e.y
                if e.kind=="walkGap" then
                    fromX,fromY=e.fx,e.fy
                    toX,toY=e.x,e.y
                end
                -- Record the actual planned edge. A long merged walk
                -- may fail near the destination; estimating fromX +/- 1
                -- fabricated invalid edges such as X0 -> X-1.
                if fromX<0 or fromX>=world.w or fromY<0
                    or fromY>=world.h or toX<0 or toX>=world.w
                    or toY<0 or toY>=world.h then
                    fromX,fromY=e.fx,e.fy
                    toX,toY=e.x,e.y
                end
                if active and not dropPause and not guardPaused then
                    local key=tostring(fromY*world.w+fromX)..">"
                        ..tostring(toY*world.w+toX)..":"..e.kind
                    edgeFailures[key]=(edgeFailures[key] or 0)+1
                    if edgeFailures[key]>=2 then
                        failedEdges[key]=os.clock()+
                            ((e.kind=="jump" or e.kind=="stair") and 8 or 20)
                        edgeFailures[key]=0
                        print("[AUTO FARM NAV] Edge failed twice; pause edge",
                            e.kind,fromX,fromY,"->",toX,toY)
                    else
                        print("[AUTO FARM NAV] Keeping edge for retry",
                            e.kind,fromX,fromY,"->",toX,toY)
                    end
                end
                print("[AUTO FARM ROAM] Failed",e.kind,fromX,fromY,
                    "->",toX,toY,"at step",i,"/",#route)
                break
            end
            touchRelease()
            i=last+1
        end
        if success and target.kind=="plant" and plantSweep.firstConfirmedRow~=target.ty then
            plantSweep.firstConfirmedRow=nil
            plantSweep.firstStableAt=nil
            plantSweep.nearOnlyUntil=os.clock()+1
        end
        touchUnhook()
        if success and startX and target.tx~=startX
            and phase~="plant" and phase~="harvest" then
            preferredDir=target.tx>startX and 1 or -1
        end
        if not success then
            if dropPause or guardPaused or not alive() or ownRun~=run then
                return false,"interrupted"
            end
            navFailures[target.key]=(navFailures[target.key] or 0)+1
            if navFailures[target.key]>=3 then
                roamCooldown[target.key]=os.clock()+12
                navFailures[target.key]=nil
                print("[AUTO FARM ROAM] Route retry exhausted; cool target 12s")
                return false,"blocked"
            end
            print("[AUTO FARM ROAM] Same target retry",
                navFailures[target.key],"/3")
            return false,"retry"
        elseif alive() and ownRun==run then
            navFailures[target.key]=nil
            print("[AUTO FARM ROAM] Arrived for",target.kind,target.tx,target.ty)
        end
        return success,success and "arrived" or "blocked"
    end
    -- Small dropList pass, not a world-grid scan. Used to avoid repeated
    -- Harvest <-> Collect transitions when no immediately useful loot exists.
    local function anyFarmLoot()
        if not collectOn then return false end
        local fn=rawget(world,"dropList")
        if type(fn)~="function" then return false end
        local ok,drops=pcall(fn)
        if not ok or type(drops)~="table" then return false end
        for _,d in pairs(drops) do
        if _CHLHelpers.isHiddenCollectDrop(d) then continue end
            if type(d)=="table" and type(d.uid)=="number"
                and type(d.x)=="number" and type(d.y)=="number"
                and type(d.id)=="number" and (tonumber(d.n) or 0)>0
                and not d.pending and not d.taking and not d.display
                and (touchCooldown[d.uid] or 0)<=os.clock()
                and not reservedAutoDropPile(d) and cropDrop(d)
                and (d.id==112 or _CHLHelpers.countItem(d.id)<200) then
                return true
            end
        end
        return false
    end
    rotation.releaseLootTargets=function()
        local pending=plantSweep.deferredLoot or {}
        for key,target in pairs(pending) do
            if target.world~=refs.worldKey() then pending[key]=nil
            elseif _CHLHelpers.hasDropAtPlaceTile(target.x,target.y,true)==false then
                pending[key]=nil
                plantSweep.skipped[key]=nil;plantSweep.missed[key]=nil
                unreachable.tiles[key]=nil
                if target.rowCooldown and unreachable.rows[target.y]==target.rowCooldown then unreachable.rows[target.y]=nil end
                roamCooldown["plant:"..key]=nil;navFailures["plant:"..key]=nil
                print("[AUTO FARM PLANT RETRY AFTER COLLECT]",target.x,target.y)
            end
        end
    end
    local function nextPhase(reason)
        if phase=="collect" then rotation.releaseLootTargets() end
        if phase=="plant" and plantOn and seedId
            and _CHLHelpers.countItem(seedId)>0 and hasPlantWork(true) then
            -- A deferred route/native confirmation is unfinished Plant work,
            -- not permission to bounce through an empty Collect phase.
            resetPlantSweep()
            nextAction=os.clock()+0.25
            return
        end
        rotation.drainLoot=nil
        if phase=="plant" and collectOn and anyFarmLoot() then
            rotation.collectAfterPlant=nil
            phase="collect"
            rotation.drainLoot=true
            nextAction=os.clock()+0.15
            print("[LOCAL ROTATION] Plant finished -> leftover Collect")
            return
        end
        if farmBlockOnly and not rotation.enabled then
            phase="collect"
            nextAction=os.clock()+0.5
            return
        end
        local order={"plant","harvest","collect"}
        local original=phase
        local idx=1
        for j,v in ipairs(order) do if v==original then idx=j;break end end
        for step=1,3 do
            local candidate=order[(idx+step-1)%3+1]
            local permitted=(candidate=="plant" and plantOn and seedId
                    and db[seedId] and db[seedId].kind=="seed"
                    and (_CHLHelpers.countItem(seedId)>0 or
                        -- Rotation low soil: the dropped pile is NOT a refill
                        -- source (refill is disabled), so it can't enable Plant.
                        (os.clock()>=refillRetryAt and seedStashDrop()~=nil))
                    and hasPlantWork(true))
                or (candidate=="harvest" and harvestOn
                    and os.clock()>=harvestUnreachableUntil
                    and (treeData or next(observedTrees)~=nil)
                    and type(punch)=="function")
                or (candidate=="collect" and collectOn
                    and type(rawget(world,"dropList"))=="function")
            if permitted then
                if original=="harvest" and candidate~="harvest" then
                    tractor.unequip("Harvest -> "..candidate)
                end
                phase=candidate
                plantPending=nil
                plantSweep.pending={};plantSweep.inflight={}
                harvestPending=nil
                if phase=="plant" then resetPlantSweep() end
                if phase~=original then
                    print("[AUTO FARM PHASE]",original,"->",phase,
                        "|",tostring(reason))
                end
                nextAction=os.clock()+((original=="plant" and phase=="harvest") and 0.15 or 0.45)
                status("Phase: "..phase)
                return
            end
        end
        -- All enabled phases are temporarily unavailable; keep Farm ON
        -- and let the recovery scanner discover inventory/tree references.
        phase=original
        nextAction=os.clock()+2
        status("ON (WAIT) | seed/tree/punch/drop data not yet ready")
    end

    -- Rotation controller is serviced from the ONE Farm coroutine. No competing
    -- player movement task and no independent full-map scan.
    -- A Rotation wait that repeats without interruption for longer than
    -- `limit` seconds stops Rotation with a visible reason. A gap of more
    -- than 3s between calls (Farm work resumed, pause) restarts the timer.
    -- Stored on `rotation` to avoid new locals in this large Farm proto.
    rotation.waitLimit=15
    function rotation.waitExpired(reason)
        local now=os.clock()
        if rotation.waitReason~=reason
            or now-(rotation.waitLast or 0)>3 then
            rotation.waitReason=reason
            rotation.waitSince=now
        end
        rotation.waitLast=now
        if now-rotation.waitSince<rotation.waitLimit then return false end
        warn("[ROTATION] Timeout",rotation.waitLimit,"s |",reason)
        rotationRequestStop("Rotation timeout: "..reason)
        status("ROTATION STOP | timeout: "..reason)
        return true
    end
    function rotation.waitStatus(reason)
        local left=math.max(0,rotation.waitLimit-
            (os.clock()-(rotation.waitSince or os.clock())))
        status("ROTATION WAIT | "..reason.." | stop in "..math.ceil(left).."s")
    end
    -- v1.0.170 notification label for the current Farm/Rotation work.
    rotation.activityLabel=function(mode,ph)
        if mode=="farm" then
            return ({plant="Tanam (Plant) - zigzag dari baris bawah",
                harvest="Panen (Harvest) - zigzag dari baris bawah",
                collect="Ambil loot yang tertinggal (Collect)",
                refill="Ambil seed (Refill)"})[ph] or ("Farm: "..tostring(ph))
        end
        return ({goBreak="Jalan ke titik Break (PNB)",
            breaking="PNB: Place + Break + Collect",
            goHome="Kembali ke kebun",
            goSeed="Bawa seed ke titik Drop Seed",
            goBlock="Bawa block ke titik Drop Block"})[mode] or tostring(mode)
    end
    rotation.pileX=function(kind)
        local rt=env.ChliseHubDropRuntime
        local used=kind=="block" and rt and rt.lastBlockPoint
        if used and used.world==refs.worldKey() then return used.dropX end
        local saved=rotation.dropConfig()
        local p=type(saved)=="table" and saved.world==refs.worldKey()
            and type(saved.points)=="table" and saved.points[kind] or nil
        return type(p)=="table" and type(p.dropX)=="number" and p.dropX or nil
    end
    -- Leave the pile with a native jump and confirm its landing before returning.
    rotation.dropEscape=function(run,pileX,homeX)
        if env.ChliseHubDropEscape==false then return false end
        local hooked=touchHook()
        if not hooked then return false end
        if not groundedCheckpoint(run) then touchUnhook();return false end
        local state,x,y=touchPosition()
        if not state then touchUnhook();return false end
        local n=math.clamp(math.floor(tonumber(env.ChliseHubDropEscapeTiles) or 3),2,5)
        local dir=homeX and homeX>x and 1 or -1
        if pileX and x~=pileX then dir=x>pileX and 1 or -1 end
        local moved=false
        local attempted=false
        for _,d in ipairs({dir,-dir}) do
            for k=n,5 do
                local tx=x+d*k
                if tx>=0 and tx<world.w and (not pileX or math.abs(tx-pileX)>=n) then
                    for _,ty in ipairs({y,y-1,y+1,y-2,y+2}) do
                        if ty>=0 and touchGround(tx,ty) then
                            attempted=true
                            moved=roamStepExec({kind="longjump",fx=x,fy=y,x=tx,y=ty},run)
                                and groundedCheckpoint(run,ty,tx)
                            break
                        end
                    end
                end
                if attempted then break end
            end
            if attempted then break end
        end
        touchUnhook()
        print("[DROP ESCAPE] Native jump",moved and "landed" or "blocked",x,y)
        return moved
    end
    -- v1.0.170: after Break, is there leftover crop loot that Plant will
    -- NOT sweep anyway (other rows, or behind the plant direction)?
    rotation.leftoverBehind=function()
        local fn=rawget(world,"dropList")
        if type(fn)~="function" then return false end
        local ok,drops=pcall(fn)
        if not ok or type(drops)~="table" then return false end
        local s0,px,py=touchPosition()
        if not s0 then return false end
        local dir=preferredDir>=0 and 1 or -1
        -- v1.0.173: only trigger the dedicated post-Break collect for loot
        -- that is NEAR. Far leftover loot (e.g. across the whole farm) is
        -- picked up for free by the next Plant/Harvest zigzag sweep, so a
        -- separate trip there just means a long detour ("muter-muter").
        local maxTiles=tonumber(env.ChliseHubLeftoverNearTiles) or 18
        for _,d in pairs(drops) do
        if _CHLHelpers.isHiddenCollectDrop(d) then continue end
            if type(d)=="table" and type(d.x)=="number" and type(d.y)=="number"
                and (tonumber(d.n) or 0)>0 and not d.display
                and cropDrop(d) and not reservedAutoDropPile(d)
                and (d.id==112 or _CHLHelpers.countItem(d.id)<200) then
                local dx,dy=math.floor(d.x),math.floor(d.y)
                if (math.abs(dx-px)+math.abs(dy-py))<=maxTiles
                    and (dy~=py or (dx-px)*dir<0) then return true end
            end
        end
        return false
    end
    rotation.resumeAfterPNB=function()
        rotation.mode="farm"
        rotation.blockId=nil
        rotation.home=nil
        -- After Break: seeds in the bag (incl. those collected during
        -- PNB) are planted FIRST when empty soil exists; then Harvest.
        -- Otherwise Harvest and its touch-collect follow Break.
        local canPlant=plantOn and seedId and _CHLHelpers.countItem(seedId)>0
            and hasPlantWork(true)
        local resumeCollect=rotation.drainLoot and collectOn and anyFarmLoot()
        phase=(canPlant and "plant") or (resumeCollect and "collect")
            or (harvestOn and "harvest")
            or (plantOn and "plant" or "collect")
        -- v1.0.170: after Break, pick up leftover loot FIRST unless
        -- it lies ahead on the row Plant sweeps anyway.
        if not canPlant and collectOn and env.ChliseHubLeftoverCollect~=false
            and rotation.leftoverBehind() then
            phase="collect"
            rotation.drainLoot=true
            print("[AUTO FARM LEFTOVER] loot left after Break -> collect until clear")
        end
        if phase~="collect" then rotation.drainLoot=nil end
        rotation.collectAfterPlant=canPlant and collectOn and env.ChliseHubLeftoverCollect~=false or nil
        harvestScanAt=0
        harvestUnreachableUntil=0
        orderedHarvestGoal=nil
        rotationPlantCheckAt=0
        rotationPlantExhausted=false
        if phase=="plant" then resetPlantSweep() end
        nextAction=os.clock()+0.12
        print("[ROTATION] RESUME WORK ->",phase,
            "| native work selection; no home detour")
        return true
    end
    local function rotationStep(run)
        _CHLHelpers.hitchMark("rotationStep")
        if not rotation.enabled then return false end
        -- The native world table is reused across worlds: a world switch
        -- during travel/PNB must cancel, never reuse saved coordinates.
        if rotation.mode~="farm" and rotation.world
            and rotation.world~=refs.worldKey() then
            warn("[ROTATION] World changed during",rotation.mode)
            if rotation.mode=="breaking" then
                local pnb=env.ChliseHubRotationPNB
                if pnb then pnb.stopPlace();pnb.stopBreak();pnb.stopCollect() end
            end
            rotationRequestStop("World changed during Rotation")
            status("ROTATION STOP | world changed")
            return true
        end
        -- Saved Seed/Block drop tiles (+ observed landing tiles) are never
        -- taken by the PNB collector while Rotation runs.
        do
            local reserved=env.ChliseHubReservedDropTiles
            if type(reserved)~="table" then
                reserved={}
                env.ChliseHubReservedDropTiles=reserved
            end
            local saved=rotation.dropConfig()
            if type(saved)=="table" and saved.world==refs.worldKey()
                and type(saved.points)=="table" then
                for _,name in ipairs({"seed","block","block2"}) do
                    local p=saved.points[name]
                    if type(p)=="table" and type(p.dropX)=="number"
                        and type(p.dropY)=="number" then
                        reserved[p.dropX..","..p.dropY]=true
                    end
                end
            end
        end
        if rotation.mode=="farm" then
            -- Rotation drops full seed only when the WHOLE world lacks
            -- a physical planting spot. Failed navigation is not proof
            -- that an empty valid planting tile has been filled.
            local drop=env.ChliseHubDropRuntime
            local returning=drop and type(drop.rotationSeedReturning)=="function"
                and drop.rotationSeedReturning(seedId)
            local seedOK=seedId and rotation.selectedSeed==seedId
            local fullSeed=seedOK and (_CHLHelpers.countItem(seedId)>=200 or _CHLHelpers.itemMaxed(seedId))
            -- A successful refill must finish its return path before
            -- Rotation evaluates any new planting/drop trip.
            if phase=="refill" then return false end
            -- Throttled full-world audit of remaining planting spots.
            local freshAudit=false
            if seedOK and not returning
                and os.clock()>=(rotation.seedPlantCheckAt or 0) then
                rotation.seedPlantCheckAt=os.clock()+2
                local spots=rotation.countPlantSpots(rotation.lowSoilSpots)
                rotation.plantSpotsLeft=spots
                rotation.lowSoil=spots<=rotation.lowSoilSpots
                rotation.seedPlantAvailable=spots>0
                freshAudit=true
            end
            -- Drop the seed above what the remaining spots can use and come
            -- back to `home`. `keep` seeds stay in the inventory.
            local function seedTrip(keep,label)
                -- Long trips use the Farm's Direct route (fast, reliable);
                -- the V68 drop navigator then only covers the stand tile.
                if label~="return" then
                    local saved=rotation.dropConfig()
                    local sp=type(saved)=="table" and saved.world==refs.worldKey()
                        and type(saved.points)=="table" and saved.points.seed or nil
                    local s1,px,py=touchPosition()
                    if type(sp)=="table" and type(sp.dropX)=="number"
                        and type(sp.dropY)=="number" and s1 and px then
                        local tx,ty=sp.dropX,sp.dropY
                        local face=(px>tx and -1) or (px<tx and 1)
                            or (sp.facing==-1 and -1 or 1)
                        local sx=tx-face
                        if not (px==sx and py==ty) and touchGround(sx,ty) then
                            rotation.mode="goSeed"
                            rotation.seedStand={x=sx,y=ty}
                            rotation.seedKeep=keep
                            rotation.seedLabel=label
                            rotation.world=refs.worldKey()
                            rotation.navFails=0
                            rotation.settleStarted=nil
                            touchUnhook()
                            print("[ROTATION SEED DROP]",label,"| travel (Direct) to stand",
                                sx,ty,"| drop tile",tx,ty)
                            nextAction=os.clock()+0.10
                            return true
                        end
                    end
                end
                touchUnhook()
                local s,x,y=touchPosition()
                if not s or not s.grounded then
                    nextAction=os.clock()+0.25
                    return true
                end
                if not drop or type(drop.rotationSeedTrip)~="function" then
                    status("ROTATION SEED DROP WAIT | bridge belum siap")
                    nextAction=os.clock()+1
                    return true
                end
                print("[ROTATION SEED DROP]",label,"| stock",_CHLHelpers.countItem(seedId),
                    "| keep",keep,"| spots left",rotation.plantSpotsLeft or "-")
                local ok,done,why=pcall(drop.rotationSeedTrip,seedId,{x=x,y=y},keep)
                if not ok or not done then
                    rotation.seedDropRetryAt=os.clock()+5
                    warn("[ROTATION SEED DROP RETRY]",tostring(ok and why or done))
                    status("ROTATION SEED DROP RETRY | "..tostring(ok and why or done))
                else
                    rotation.seedDropRetryAt=0
                    print("[ROTATION SEED DROP] completed | stock",_CHLHelpers.countItem(seedId))
                end
                nextAction=os.clock()+0.25
                return true
            end
            if fullSeed and not returning and freshAudit
                and plantOn then
                if rotation.seedPlantAvailable then
                    -- Revisit previously completed lower rows if newly
                    -- emptied soil is present there. Throttle the audit
                    -- instead of resetting the sweep every Farm tick.
                    if phase~="plant" or not plantSweep.row then
                        local previous=phase
                        resetPlantSweep()
                        plantPending=nil
                        phase="plant"
                        rotationPlantExhausted=false
                        rotationPlantCheckAt=0
                        nextAction=os.clock()+0.10
                        print("[ROTATION SEED FULL -> PLANT]",
                            "stock",_CHLHelpers.countItem(seedId),
                            "| before",previous,
                            "| full-world planting spot found")
                        status("ROTATION PLANT PRIORITY | seed full, soil available")
                        return true
                    end
                    -- An active Plant sweep must continue uninterrupted.
                    return false
                end
            end
            -- Keep leftover seed; only a native full-item event starts a trip.
            if seedOK and (returning or (fullSeed and not rotation.seedPlantAvailable))
                and os.clock()>=(rotation.seedDropRetryAt or 0) then
                return seedTrip(0,returning and "return" or "item maxed")
            end
            local blockId=rotation.selectedBlock
            if not blockId then return false end
            local stock=_CHLHelpers.countItem(blockId)
            if stock<=0 then return false end
            local full=stock>=200 or _CHLHelpers.itemMaxed(blockId)
            -- v1.0.155 AUTO FARM (Rotation engine, no PNB): a FULL block
            -- stack is dropped at Posisi Drop Block instead of PNB.
            if rotation.noPNB then
                if not full or os.clock()<(rotation.blockDropRetryAt or 0) then return false end
                local drop=env.ChliseHubDropRuntime
                if not drop or type(drop.farmDropTrip)~="function" then return false end
                touchUnhook()
                local s0,hx,hy=touchPosition()
                if not s0 or not s0.grounded then nextAction=os.clock()+0.25;return true end
                do
                    local saved=rotation.dropConfig()
                    local bp=type(saved)=="table" and saved.world==refs.worldKey()
                        and type(saved.points)=="table" and saved.points.block or nil
                    if type(bp)=="table" and type(bp.dropX)=="number" and type(bp.dropY)=="number" then
                        local tx,ty=bp.dropX,bp.dropY
                        local face=(hx>tx and -1) or (hx<tx and 1) or (bp.facing==-1 and -1 or 1)
                        -- v1.0.159: stand on whichever side of the pile is a
                        -- real floor (X4 Y53 was a stair block -> old code
                        -- fell back to walking the whole way).
                        local sx=nil
                        for _,cand in ipairs({tx-face,tx+face}) do
                            if cand>=0 and cand<world.w and touchGround(cand,ty) then sx=cand;break end
                        end
                        if sx and not (hx==sx and hy==ty) then
                            rotation.mode="goBlock"
                            rotation.blockStand={x=sx,y=ty}
                            rotation.blockHome={x=hx,y=hy}
                            rotation.world=refs.worldKey()
                            rotation.navFails=0
                            rotation.settleStarted=nil
                            print("[AUTO FARM FULL DROP] block",blockId,"| stock",stock,
                                "| travel (Direct) to stand",sx,ty,"| home",hx,hy)
                            nextAction=os.clock()+0.10
                            return true
                        end
                    end
                end
                print("[AUTO FARM FULL DROP] start block ID",blockId,"| stock",stock,"| home",hx,hy)
                status("AUTO FARM | block penuh -> drop")
                local okT,doneT,whyT=pcall(drop.farmDropTrip,"block",blockId,{x=hx,y=hy},true)
                if not okT or not doneT then
                    rotation.blockDropRetryAt=os.clock()+8
                    warn("[AUTO FARM FULL DROP] retry in 8s |",tostring(okT and whyT or doneT))
                    status("AUTO FARM DROP RETRY | "..tostring(okT and whyT or doneT))
                else
                    rotation.blockDropRetryAt=0
                end
                nextAction=os.clock()+0.25
                return true
            end
            -- If a partial PNB stock could not be placed, avoid cycling
            -- Farm -> Break -> Farm every frame while keeping it intact.
            if not full and os.clock()<(rotation.partialBreakRetryAt or 0)
                then return false end
            local exhausted=false
            if not full then
                -- Finish eligible loot before partial PNB or mature-tree priority.
                -- Full stacks still interrupt above, then resume the drain.
                if phase=="collect" and rotation.drainLoot and anyFarmLoot() then return false end
                -- Partial stock is only eligible after Plant has switched to
                -- Harvest/Collect. A full stack can interrupt Plant immediately.
                if phase~="harvest" and phase~="collect" then return false end
                local now=os.clock()
                if now>=rotationPlantCheckAt then
                    rotationPlantCheckAt=now+1
                    local emptySpots=not hasPlantWork(true)
                    local noSeed=seedId and _CHLHelpers.countItem(seedId)<=0
                    -- Low soil: the dropped pile is not a refill source.
                    local stash=noSeed and not emptySpots
                        and not rotation.lowSoil and seedStashDrop() or nil
                    rotationPlantExhausted=emptySpots or (noSeed and not stash)
                end
                exhausted=rotationPlantExhausted
                if not exhausted then return false end
                -- A route hold/cooldown does not prove that the world has no mature crops.
                local ready=harvestOn and rotation.matureHarvestTarget() or nil
                if ready then
                    if phase~="harvest" and now>=harvestUnreachableUntil then
                        harvestScanAt=0
                        phase="harvest"
                        nextAction=now+0.10
                        print("[ROTATION] HARVEST PRIORITY | ready at",ready.x,ready.y,
                            "| block",stock,"<",rotation.threshold)
                    end
                    return false
                end
            end
            local saved=rotation.dropConfig()
            local p=saved and saved.points and saved.points.breakPoint
            local s,x,y=touchPosition()
            if not p or not p.x or not p.y or not s or not s.grounded
                or not roamOn or saved.world~=refs.worldKey() then
                local why="simpan Posisi Break pada world ini + Auto Roam ON"
                if rotation.waitExpired(why) then return true end
                rotation.waitStatus(why)
                nextAction=os.clock()+2
                return true
            end
            -- Rotation only needs a cheap support test. Both Dirt (solid)
            -- and Platform (one-way) count as stable ground, using the
            -- same verified Farm collision-aware predicate.
            if not touchGround(x,y)
                or not touchGround(math.floor(p.x),math.floor(p.y)) then
                local why="posisi Farm/Break belum punya support (Dirt/Platform)"
                if rotation.waitExpired(why) then return true end
                rotation.waitStatus(why)
                nextAction=os.clock()+1
                return true
            end
            -- Tractor slows down long routes and must not stay equipped
            -- while travelling to the Break point.
            if not tractor.unequip("Rotation -> Break") and tractor.active then
                local why="cannot unequip tractor"
                if rotation.waitExpired(why) then return true end
                rotation.waitStatus(why)
                nextAction=os.clock()+1
                return true
            end
            -- Never drop a partial seed stack merely to prepare for PNB.
            if seedOK
                and (phase~="plant" or (rotation.plantSpotsLeft or 0)==0)
                and _CHLHelpers.countItem(seedId)>=200
                and os.clock()>=(rotation.seedDropRetryAt or 0) then
                return seedTrip(0,"before PNB")
            end
            rotation.waitReason=nil
            rotation.world=refs.worldKey()
            rotation.blockId=blockId
            rotation.home={x=x,y=y}
            rotation.mode="goBreak"
            rotation.navFails=0
            rotation.settleStarted=nil
            rotation.started=os.clock()
            touchUnhook()
            print("[ROTATION] BREAK TRIGGER",full and "FULL 200" or "PLANT EXHAUSTED",
                "| block",blockId,"stock",stock,
                "| break",p.x,p.y,"| home",x,y)
            return true
        end
        if rotation.mode=="goBreak" or rotation.mode=="goHome"
            or rotation.mode=="goSeed" or rotation.mode=="goBlock" then
            if running or breakRunning then
                status("ROTATION WAIT | PNB still stopping")
                nextAction=os.clock()+0.2
                return true
            end
            if rotation.mode=="goHome" then
                return rotation.resumeAfterPNB()
            end
            local dest
            if rotation.mode=="goBreak" then
                local saved=rotation.dropConfig()
                dest=saved and saved.world==refs.worldKey()
                    and saved.points and saved.points.breakPoint or nil
            elseif rotation.mode=="goSeed" then
                dest=rotation.seedStand
            elseif rotation.mode=="goBlock" then
                dest=rotation.blockStand
            else
                dest=rotation.home
            end
            if not dest or not dest.x or not dest.y then
                warn("[ROTATION] Missing destination; cancelled")
                rotationRequestStop("Rotation destination missing")
                return true
            end
            -- Do not rescan the world or attempt an unsupported endpoint.
            -- Platform and ordinary solid floors both pass touchGround().
            if not touchGround(math.floor(dest.x),math.floor(dest.y)) then
                local why=rotation.mode.." destination support missing at "..
                    math.floor(dest.x)..","..math.floor(dest.y)
                if rotation.waitExpired(why) then return true end
                rotation.waitStatus(why)
                nextAction=os.clock()+1
                return true
            end
            rotation.waitReason=nil
            local s,x,y=touchPosition()
            if not s or s.dead then
                rotation.settleStarted=nil
                nextAction=os.clock()+0.25
                return true
            end
            local targetX,targetY=math.floor(dest.x),math.floor(dest.y)
            if x~=targetX or y~=targetY then
                -- Movement may still be completing a jump/fall or coasting
                -- after navigation. Do not treat transient airborne state as
                -- an invalid destination or count it as a route failure.
                rotation.settleStarted=nil
                if not s.grounded then
                    touchRelease()
                    nextAction=os.clock()+0.20
                    return true
                end
                local moved,why=roamStep(run,nil,{
                    kind="return",x=targetX,y=targetY})
                local arrived,ax,ay=touchPosition()
                if arrived and arrived.grounded
                    and ax==targetX and ay==targetY then
                    touchUnhook()
                    rotation.navFails=0
                    rotation.settleStarted=os.clock()
                    print("[ROTATION NAV ARRIVED]",rotation.mode,
                        "X",ax,"Y",ay,"| settling 1 second")
                    return true
                end
                if why=="blocked" or why=="empty" then
                    rotation.navFails+=1
                    print("[ROTATION NAV RETRY]",rotation.mode,
                        rotation.navFails,"/5 |",tostring(why),
                        "| current",ax or "-",ay or "-",
                        "| target",targetX,targetY)
                    if rotation.navFails>=5 and rotation.mode=="goBlock" then
                        warn("[AUTO FARM FULL DROP] stand unreachable",targetX,targetY,"| retry in 30s")
                        rotation.mode="farm"
                        rotation.blockStand=nil
                        rotation.blockDropRetryAt=os.clock()+30
                        rotation.navFails=0
                    elseif rotation.navFails>=5 and rotation.mode=="goSeed" then
                        -- A seed trip is optional: back to Farm, retry later.
                        warn("[ROTATION SEED DROP] stand unreachable",targetX,targetY,
                            "| retry in 30s")
                        rotation.mode="farm"
                        rotation.seedStand=nil
                        rotation.seedDropRetryAt=os.clock()+30
                        rotation.navFails=0
                    elseif rotation.navFails>=5 then
                        warn("[ROTATION] Navigation unreachable at",
                            targetX,targetY)
                        rotationRequestStop("Rotation path failed after retries")
                    end
                elseif moved then
                    rotation.navFails=0
                end
                return true
            end
            if not s.grounded then
                -- The tile matches but landing has not finished.
                rotation.settleStarted=nil
                touchRelease()
                nextAction=os.clock()+0.15
                return true
            end
            -- Neutralize all simulated keys and release the Farm movement
            -- controller BEFORE the 1-second arrival confirmation. Native
            -- coasting is tolerated while the avatar stays on target tile.
            touchUnhook()
            if not rotation.settleStarted then
                rotation.settleStarted=os.clock()
                print("[ROTATION NAV ARRIVED]",rotation.mode,
                    "X",x,"Y",y,"| settling 1 second")
            end
            local stableFor=os.clock()-rotation.settleStarted
            if stableFor<1 then
                status("ROTATION SETTLE | "..rotation.mode..
                    " X"..x.." Y"..y.." | "..tostring(math.ceil((1-stableFor)*10)/10).."s")
                nextAction=os.clock()+0.10
                return true
            end
            rotation.settleStarted=nil
            rotation.navFails=0
            print("[ROTATION NAV READY]",rotation.mode,
                "X",x,"Y",y,"| 1 second verified")
            if rotation.mode=="goBlock" then
                -- v1.0.157: Direct brought us to the Drop Block stand.
                -- Drop here, then return home via Direct (goHome).
                rotation.mode="farm"
                rotation.blockStand=nil
                local dropRt=env.ChliseHubDropRuntime
                local bid=rotation.selectedBlock
                if bid and dropRt and type(dropRt.farmDropTrip)=="function" then
                    local ok,done,why=pcall(dropRt.farmDropTrip,"block",bid,{x=x,y=y},true)
                    -- v1.0.170: leave the pile AT ONCE via Direct (a few
                    -- tiles), then re-check the bag. Blocks picked back up
                    -- -> fly back to the stand and drop again (max 3x).
                    if ok and done then
                        rotation.dropEscape(run,rotation.pileX("block"),
                            rotation.blockHome and rotation.blockHome.x)
                        task.wait(0.4)
                        if _CHLHelpers.countItem(bid)>0 then
                            rotation.blockRedrop=(rotation.blockRedrop or 0)+1
                            if rotation.blockRedrop<=3 then
                                print("[AUTO FARM FULL DROP] bag still has",_CHLHelpers.countItem(bid),
                                    "block -> back to stand",rotation.blockRedrop,"/3")
                                rotation.mode="goBlock"
                                rotation.blockStand={x=x,y=y}
                                nextAction=os.clock()+0.2
                                return true
                            end
                            done=false
                            why="block masih ".._CHLHelpers.countItem(bid).." di tas setelah 3x drop (tumpukan terambil lagi?)"
                        else
                            env.ChliseHubNotify("Drop","Block berhasil di-drop","ok",3)
                        end
                    end
                    rotation.blockRedrop=0
                    if not ok or not done then
                        rotation.blockDropRetryAt=os.clock()+8
                        warn("[AUTO FARM FULL DROP] retry in 8s |",tostring(ok and why or done))
                        status("AUTO FARM DROP RETRY | "..tostring(ok and why or done))
                    else
                        rotation.blockDropRetryAt=0
                        -- v1.0.165: never "go home" ONTO/next to the pile:
                        -- home X3 Y53 was the pile tile itself -> picked the
                        -- 200 back up -> endless drop loop (01:50 log).
                        local hb=rotation.blockHome
                        local saved=rotation.dropConfig()
                        local bp=dropRt.lastBlockPoint or (type(saved)=="table" and type(saved.points)=="table" and saved.points.block or nil)
                        local nearPile=false
                        if hb and type(bp)=="table" and type(bp.dropX)=="number" then
                            nearPile=math.abs(hb.x-bp.dropX)<=1 and math.abs(hb.y-bp.dropY)<=1
                        end
                        if hb and not nearPile then
                            rotation.home=hb
                            rotation.mode="goHome"
                        else
                            print("[AUTO FARM FULL DROP] home is next to the pile -> continue Farm from here")
                            phase=harvestOn and "harvest" or (plantOn and "plant" or "collect")
                            harvestScanAt=0
                            orderedHarvestGoal=nil
                        end
                    end
                end
                rotation.blockHome=nil
                nextAction=os.clock()+0.20
                return true
            end
            if rotation.mode=="goSeed" then
                -- At the stand tile: drop (V68 covers only facing/last step)
                -- and stay here; Farm continues from this position.
                local dropRt=env.ChliseHubDropRuntime
                local keep,label=rotation.seedKeep or 0,rotation.seedLabel or "trip"
                rotation.mode="farm"
                rotation.seedStand=nil
                if seedId and dropRt and type(dropRt.rotationSeedTrip)=="function" then
                    print("[ROTATION SEED DROP]",label,"| at stand",x,y,
                        "| stock",_CHLHelpers.countItem(seedId),"| keep",keep)
                    local ok,done,why=pcall(dropRt.rotationSeedTrip,seedId,
                        {x=x,y=y},keep)
                    if not ok or not done then
                        -- Retry RIGHT HERE (already at the stand) instead
                        -- of walking off to Harvest and coming back.
                        rotation.seedRetryN=(rotation.seedRetryN or 0)+1
                        if rotation.seedRetryN<=3 then
                            rotation.mode="goSeed"
                            rotation.seedStand={x=x,y=y}
                            rotation.seedKeep=keep
                            rotation.seedLabel=label
                            warn("[ROTATION SEED DROP RETRY] in place",rotation.seedRetryN,"/3 |",
                                tostring(ok and why or done))
                            status("ROTATION SEED DROP RETRY (here) | "..tostring(ok and why or done))
                            nextAction=os.clock()+0.6
                            return true
                        end
                        rotation.seedRetryN=0
                        rotation.seedDropRetryAt=os.clock()+5
                        warn("[ROTATION SEED DROP RETRY]",tostring(ok and why or done))
                        status("ROTATION SEED DROP RETRY | "..tostring(ok and why or done))
                    else
                        rotation.seedRetryN=0
                        rotation.seedDropRetryAt=0
                        print("[ROTATION SEED DROP] completed | stock",_CHLHelpers.countItem(seedId))
                        rotation.dropEscape(run,rotation.pileX("seed"),nil)
                        env.ChliseHubNotify("Drop","Seed berhasil di-drop","ok",3)
                    end
                end
                nextAction=os.clock()+0.20
                return true
            end
            if rotation.mode=="goHome" then
                return rotation.resumeAfterPNB()
            end
            -- Reuse the SAVED Place/Break grids and delays without touching
            -- either manual UI toggle. The block being broken is the chosen crop.
            if _CHLHelpers.selectedCount()==0 or #_CHLHelpers.breakList()==0 then
                warn("[ROTATION] Configure Place grid and Break grid first")
                rotationRequestStop("Rotation grids missing")
                return true
            end
            rotation.previousPlaceId=selectedId
            selectedId=rotation.blockId
            local pnb=env.ChliseHubRotationPNB
            if not pnb then
                rotationRequestStop("PNB bridge missing")
                return true
            end
            local okCollect,collectStarted=pcall(pnb.startCollect)
            local okBreak,breakStarted=pcall(pnb.startBreak)
            local okPlace,placeStarted=pcall(pnb.startPlace)
            print("[ROTATION PNB] collect",okCollect,collectStarted,
                "| break",okBreak,breakStarted,
                "| place",okPlace,placeStarted,
                "| block",rotation.blockId)
            if not okCollect or not collectStarted or not okBreak
                or not breakStarted or not okPlace or not placeStarted then
                warn("[ROTATION] PNB start failed; check native punch and grids")
                pnb.stopPlace();pnb.stopBreak();pnb.stopCollect()
                selectedId=rotation.previousPlaceId
                rotationRequestStop("Rotation PNB start failed")
                return true
            end
            _CHLHelpers.maxedFlags[rotation.blockId]=nil
            rotation.mode="breaking"
            rotation.seedCapacityCheckAt=0
            rotation.seedCapacityFull=false
            rotation.lastSupervise=nil
            rotation.started=os.clock()
            rotation.lastProgress=rotation.started
            rotation.lastReport=0
            rotation.lastStock=nil
            rotation.lastGrid=nil
            rotation.lastLoot=nil
            rotation.lastRestart=rotation.started
            rotation.recoverPlaceAt=nil
            rotation.recoverPlaceCount=0
            rotation.quietSince=nil
            rotation.lastLootScanAt=0
            rotation.cachedLoot=nil
            rotation.cachedNearby=nil
            print("[ROTATION] PNB LOOP | block",rotation.blockId,
                "| Place -> Break -> Collect until selected block exhausted")
            return true
        end
        if rotation.mode=="breaking" then
            -- Use the SAME PNB engines as manual mode. This state only
            -- supervises and restarts Place after Collect refills inventory.
            local pnb=env.ChliseHubRotationPNB
            if not pnb then
                rotationRequestStop("PNB bridge disappeared")
                return true
            end
            local now=os.clock()
            -- The supervisor runs every ~0.5s. A longer gap means Farm was
            -- paused (Penjaga / Auto Drop): shift every stall timer by the
            -- paused time so a pause is never mistaken for a PNB deadlock.
            local gap=now-(rotation.lastSupervise or now)
            if gap>2 then
                rotation.lastProgress=(rotation.lastProgress or now)+gap
                rotation.lastRestart=(rotation.lastRestart or now)+gap
                if rotation.recoverPlaceAt then
                    rotation.recoverPlaceAt+=gap
                end
                rotation.quietSince=nil
                rotation.lastLootScanAt=0
                print("[ROTATION PNB RESUME] paused",math.floor(gap),
                    "s | stall timers shifted")
            end
            rotation.lastSupervise=now
            local blockId=rotation.blockId
            local stock=_CHLHelpers.countItem(blockId)
            local gridCount=pnb.gridBlocks(blockId)
            -- DropList may contain thousands of items. The Collect engine
            -- already runs its own pickup checks; Rotation only needs a
            -- periodic completion snapshot. Scan max ~1.4 Hz.
            if now-(rotation.lastLootScanAt or 0)>=1.25
                or rotation.cachedLoot==nil then
                rotation.lastLootScanAt=now
                rotation.cachedLoot,rotation.cachedNearby=
                    pnb.actionableLoot(blockId)
            end
            local loot=rotation.cachedLoot
            local nearbyLoot=rotation.cachedNearby
            local lootKnown=type(loot)=="number"
            loot=lootKnown and loot or 0
            nearbyLoot=type(nearbyLoot)=="number" and nearbyLoot or -1
            -- Nearby drops outside the selected priority / range / capacity
            -- cannot be taken here and must not block returning to Plant.
            local changed=rotation.lastStock~=stock or rotation.lastGrid~=gridCount
                or (lootKnown and rotation.lastLoot~=loot)
            if changed then rotation.lastProgress=now end
            rotation.lastStock=stock
            rotation.lastGrid=gridCount
            if lootKnown then rotation.lastLoot=loot end
            local placeLive=pnb.placeRunning()
            local breakLive=pnb.breakRunning()
            local collectLive=pnb.collectRunning()
            -- Native Auto Place stops on zero stock. A subsequent native
            -- Collect may put more blocks back in inventory. Restart Place
            -- without resetting Break or Collect; PNB phase remains shared.
            if stock>0 and not placeLive and breakLive and collectLive
                and now-rotation.lastRestart>0.8 then
                rotation.lastRestart=now
                local ok,started=pcall(pnb.startPlace)
                print("[ROTATION PNB RESTART PLACE] stock",stock,
                    "| ok",ok,"started",started)
                if ok and started then
                    rotation.lastProgress=now
                    placeLive=true
                end
            end
            -- If Break/Collect unexpectedly exit, preserve inventory and
            -- report the actual engine failure instead of a false timeout.
            if not breakLive or not collectLive then
                warn("[ROTATION PNB] Engine stopped unexpectedly | place",placeLive,
                    "break",breakLive,"collect",collectLive,"stock",stock,
                    "grid",gridCount,"loot",loot)
                rotationRequestStop("Rotation PNB engine exited")
                return true
            end
            -- The avatar must stay ON the saved Break tile: the Place/Break
            -- grids follow the player, so any drift moves the whole PNB (and
            -- can walk it onto the seed pile). Re-enter through goBreak.
            do
                local saved=rotation.dropConfig()
                local bp=type(saved)=="table" and saved.world==refs.worldKey()
                    and type(saved.points)=="table" and saved.points.breakPoint or nil
                local s2,qx,qy=touchPosition()
                if type(bp)=="table" and s2 and qx
                    and (qx~=math.floor(bp.x) or qy~=math.floor(bp.y)) then
                    rotation.offTileSince=rotation.offTileSince or now
                    if now-rotation.offTileSince>=0.4 then
                        rotation.offTileSince=nil
                        warn("[ROTATION PNB] player left Break tile | at",qx,qy,
                            "| break",bp.x,bp.y,"| pause PNB and return")
                        pnb.stopPlace();pnb.stopBreak();pnb.stopCollect()
                        if rotation.previousPlaceId then
                            selectedId=rotation.previousPlaceId
                        end
                        touchRelease()
                        rotation.mode="goBreak"
                        rotation.navFails=0
                        rotation.settleStarted=nil
                        rotation.cachedLoot=nil
                        rotation.cachedNearby=nil
                        nextAction=os.clock()+0.15
                        return true
                    end
                else
                    rotation.offTileSince=nil
                end
            end
            -- Seed FULL during PNB: every broken block drops a seed that can
            -- no longer be collected; those drops cover the Place tiles and
            -- PNB stops placing. Drop the seed stack at Posisi Drop Seed and
            -- come back to this exact Break tile, then restart PNB via the
            -- normal goBreak arrival/settle path.
            -- PNB pickup skips stacks without room, so the native
            -- item-maxed bubble may never fire. Only while loot is blocked,
            -- sample seed capacity at most once per 1.25s; no movement poll.
            if seedId and rotation.selectedSeed==seedId and stock>0
                and nearbyLoot>loot and now>=(rotation.seedCapacityCheckAt or 0) then
                rotation.seedCapacityCheckAt=now+1.25
                local seedStock=_CHLHelpers.countItem(seedId)
                rotation.seedCapacityFull=seedStock>=200
                if rotation.seedCapacityFull then
                    print("[PNB CAPACITY] seed full without requiring bubble | seed",seedStock,
                        "| block remaining",stock,"| blocked loot",nearbyLoot-loot)
                end
            end
            if seedId and rotation.selectedSeed==seedId
                and (_CHLHelpers.itemMaxed(seedId) or rotation.seedCapacityFull) and stock>0
                and nearbyLoot>loot
                and now>=(rotation.seedDropRetryAt or 0) then
                local dropRt=env.ChliseHubDropRuntime
                local s0,bx,by=touchPosition()
                -- Come back to the SAVED Break tile, never to wherever the
                -- avatar happens to be (it may have drifted onto the pile).
                local savedBp=rotation.dropConfig()
                savedBp=type(savedBp)=="table" and type(savedBp.points)=="table"
                    and savedBp.points.breakPoint or nil
                if type(savedBp)=="table" and type(savedBp.x)=="number" then
                    bx,by=math.floor(savedBp.x),math.floor(savedBp.y)
                end
                if dropRt and type(dropRt.rotationSeedTrip)=="function"
                    and s0 and s0.grounded then
                    print("[ROTATION PNB SEED FULL] seed",_CHLHelpers.countItem(seedId),
                        "| uncollectable drops",nearbyLoot-loot,
                        "| pause PNB -> drop seed -> back to",bx,by)
                    status("PNB PAUSE | seed 200 penuh -> drop seed")
                    pnb.stopPlace();pnb.stopBreak();pnb.stopCollect()
                    local ok,done,why=pcall(dropRt.rotationSeedTrip,seedId,
                        {x=bx,y=by},0)
                    if not ok or not done then
                        rotation.seedDropRetryAt=os.clock()+30
                        warn("[ROTATION PNB SEED FULL] drop failed:",
                            tostring(ok and why or done),
                            "| PNB continues; seed drops stay on the grid")
                        status("PNB | seed penuh, drop gagal: "..
                            tostring(ok and why or done))
                    else
                        rotation.seedDropRetryAt=0
                        print("[ROTATION PNB SEED FULL] dropped | seed",
                            _CHLHelpers.countItem(seedId),"| resume PNB")
                    end
                    -- Re-enter through goBreak: verifies the tile, settles
                    -- 1s and restarts Collect/Break/Place cleanly.
                    if rotation.previousPlaceId then
                        selectedId=rotation.previousPlaceId
                    end
                    rotation.mode="goBreak"
                    rotation.navFails=0
                    rotation.settleStarted=nil
                    rotation.cachedLoot=nil
                    rotation.cachedNearby=nil
                    nextAction=os.clock()+0.15
                    return true
                end
            end
            -- Detect a REAL deadlock: positive stock, empty place grid,
            -- no actionable loot, and no stock/grid progress for 12s.
            -- Nearby uncollectable drops do not block this recovery.
            if stock>0 and gridCount==0 and lootKnown and loot==0
                and now-(rotation.lastProgress or now)>=12 then
                if not rotation.recoverPlaceAt
                    or now-rotation.recoverPlaceAt>=7 then
                    rotation.recoverPlaceAt=now
                    rotation.recoverPlaceCount=(rotation.recoverPlaceCount or 0)+1
                    if rotation.recoverPlaceCount<=2 then
                        pnb.stopPlace()
                        task.wait(0.12)
                        local fresh,started=pcall(pnb.startPlace)
                        print("[ROTATION PNB RECOVER PLACE]",
                            rotation.recoverPlaceCount,"/2 | stock",stock,
                            "| started",fresh and started)
                        -- Recovery is NOT proof of progress. Preserve
                        -- lastProgress until stock or grid really changes.
                        rotation.lastRestart=now
                        return true
                    end
                    print("[ROTATION PNB STALLED] stock",stock,
                        "| empty grid | no actionable loot",
                        "| preserve inventory and return to Farm")
                    pnb.stopPlace();pnb.stopBreak();pnb.stopCollect()
                    if rotation.previousPlaceId then
                        selectedId=rotation.previousPlaceId
                        rotation.previousPlaceId=nil
                    end
                    rotation.partialBreakRetryAt=now+60
                    rotation.mode="goHome"
                    rotation.navFails=0
                    rotation.settleStarted=nil
                    rotation.cachedLoot=nil
                    rotation.cachedNearby=nil
                    rotation.lastLootScanAt=0
                    nextAction=now+0.15
                    return true
                end
            elseif changed and (stock>0 or gridCount>0) then
                rotation.recoverPlaceAt=nil
                rotation.recoverPlaceCount=0
            end
            if now-rotation.lastReport>=5 then
                rotation.lastReport=now
                print("[ROTATION PNB STATUS] block",blockId,
                    "| stock",stock,"| grid",gridCount,
                    "| collectable loot",loot,"| nearby total",nearbyLoot,
                    "| Place",placeLive,"Break",breakLive,"Collect",collectLive,
                    "| no progress",math.floor(now-rotation.lastProgress),"s")
            end
            -- Do not finish just because Place stopped; first finish breaking
            -- the existing grid and collecting the resulting loot.
            -- A quiet confirmation window absorbs delayed native inventory/drop updates.
            local finished=stock<=0 and gridCount==0 and lootKnown and loot==0
            if finished then
                rotation.quietSince=rotation.quietSince or now
            else
                rotation.quietSince=nil
            end
            if rotation.quietSince and now-rotation.quietSince>=(tonumber(env.ChliseHubPNBQuiet) or 1) then
                -- Final FRESH drop check, bypassing the 1.25s status cache.
                -- The PNB collector keeps running under the EXISTING priority
                -- grid (including the strict last-slot <=50 stock rule).
                -- Do not declare PNB complete while a reachable drop remains.
                local finalLoot,finalNearby=pnb.actionableLoot(blockId)
                local freshStock=_CHLHelpers.countItem(blockId)
                local freshGrid=pnb.gridBlocks(blockId)
                if type(finalLoot)~="number"
                    or finalLoot>0 or freshStock>0 or freshGrid>0 then
                    rotation.quietSince=nil
                    rotation.cachedLoot=finalLoot
                    rotation.cachedNearby=finalNearby
                    rotation.lastLootScanAt=0
                    print("[ROTATION PNB FINISH CHECK] stay | stock",
                        freshStock,"grid",freshGrid,
                        "| collectible drops",finalLoot or "unknown")
                    if freshStock>0 and not pnb.placeRunning() then
                        -- A freshly collected block stack has capacity to be
                        -- placed and broken again, including when it hit 200.
                        local ok,start=pcall(pnb.startPlace)
                        print("[ROTATION PNB REBREAK]",freshStock,
                            "| full",freshStock>=rotation.threshold,
                            "| started",ok and start)
                    end
                    return true
                end
                -- Nearby uncollectable or outside priority drops are reported,
                -- never silently counted as collected or used to bypass
                -- the user's last-priority rule / inventory capacity.
                if type(finalNearby)=="number" and finalNearby>0 then
                    print("[ROTATION PNB DROPS UNAVAILABLE]",finalNearby,
                        "| out of selected priority/range or inventory full")
                end
                pnb.stopPlace();pnb.stopBreak();pnb.stopCollect()
                selectedId=rotation.previousPlaceId
                rotation.previousPlaceId=nil
                -- The work engine selects its next real Plant/Harvest/
                -- Collect target. The pre-PNB position may be spawn after a
                -- rejoin and must never be a mandatory intermediate stop.
                rotation.navFails=0
                rotation.settleStarted=nil
                print("[ROTATION PNB LOOT VERIFIED] clear -> resume work | no home detour")
                return rotation.resumeAfterPNB()
            elseif now-rotation.lastProgress>=30
                and now-rotation.lastReport<0.25 then
                -- Warn, never force-stop based on elapsed time alone.
                warn("[ROTATION PNB WAIT] No stock/grid/loot changes for",
                    math.floor(now-rotation.lastProgress),
                    "s | inspect [BREAK SKIP], [COLLECT PRIORITY], [ChliseHub]")
                status("PNB WAIT | stock "..stock.." grid "..gridCount..
                    " loot "..loot.." | check break/collect grids")
            end
            return true
        end
        return false
    end
    -- Refill uses the same world route executor (walk/jump/fall/stair)
    -- from path planning through movement, never direct physics flight.
    -- Route scan cooldown/no-goal is not a physical navigation failure.
    -- State machine: Plant -> optional one refill at saved seed pile -> Plant,
    -- or Harvest when the pile is empty / all eligible soil was planted.
    function _CHLHelpers.refillNeed()
        local spots=0
        for y=0,world.h-2 do
            for x=0,world.w-1 do
                if plantSpot(x,y) then spots+=1 end
            end
            if y%10==9 then task.wait() end
        end
        return math.min(200,spots),spots
    end
    _CHLHelpers.refillPickPending={}
    function _CHLHelpers.pickRefillSeed(drop,target,live,run)
        if not live() then return 0,"refill cancelled" end
        if type(drop)~="table" or type(drop.uid)~="number" or drop.id~=seedId then
            return 0,"seed pile changed"
        end
        if _CHLHelpers.refillPickPending[drop.uid] or drop.taking or drop.pending then
            return 0,"pickup already in progress"
        end
        local sourceWorld=refs.worldKey()
        local selectedSeed=seedId
        local before=_CHLHelpers.countItem(selectedSeed)
        local pileBefore=tonumber(drop.n) or 0
        local amount=math.max(0,math.min(target-before,200-before,pileBefore))
        if amount<=0 then return 0,"target reached" end
        local take=rawget(world,"takeDrop")
        if type(take)~="function" then return 0,"native pickup unavailable" end
        _CHLHelpers.refillPickPending[drop.uid]=true
        drop.taking=true
        local ok,response=pcall(take,drop.uid,amount)
        drop.taking=false
        _CHLHelpers.refillPickPending[drop.uid]=nil
        -- Never apply a delayed receipt to another world or selected crop.
        if not live() or refs.worldKey()~=sourceWorld or seedId~=selectedSeed then
            return 0,"refill cancelled during pickup"
        end
        local awarded=ok and type(response)=="number" and response==response
            and math.max(0,math.floor(math.min(response,amount,pileBefore))) or 0
        if awarded>0 then
            -- Native takeDrop returns the received quantity; unlike the native
            -- collector it does not itself credit the local inventory/UI.
            -- Reuse the same reconciliation, which subtracts any credit already
            -- applied by the native callback and preserves changed pile counts.
            local reconciled,why=pcall(_CHLHelpers.reconcileLocal,drop,awarded,pileBefore,before)
            if not reconciled then warn("[REFILL RECEIPT] reconcile failed",tostring(why)) end
            print("[REFILL RECEIPT] UID",drop.uid,"| received",awarded,"| bag",before,
                "->",_CHLHelpers.countItem(selectedSeed))
        end
        local deadline=os.clock()+1.0
        local after=_CHLHelpers.countItem(seedId)
        while live() and after<=before and os.clock()<deadline do
            task.wait(0.08)
            after=_CHLHelpers.countItem(seedId)
        end
        -- Refused remote pickups need physical contact, not the same request
        -- repeated from the adjacent standing tile. Keep this approach short,
        -- on verified floor, and stop as soon as ANY real seed enters the bag.
        if awarded==0 and after<=before and run and live() then
            local body,bx,by=touchPosition()
            local dx,dy=math.floor(drop.x),math.floor(drop.y)
            if body and body.grounded and dy==by and math.abs(dx-bx)<=2
                and touchPathClear(bx,dx,by,3) then
                local hooked=touchHook()
                if hooked then
                    print("[REFILL APPROACH] pickup refused | UID",drop.uid,"| move toward seed",drop.x,drop.y)
                    local aim=math.clamp(drop.x,farmPhysics.HW+0.005,world.w-farmPhysics.HW-0.005)
                    local untilAt=os.clock()+1.8
                    while live() and _CHLHelpers.countItem(seedId)<=before and os.clock()<untilAt do
                        local st,_,row=touchPosition()
                        if not st or not st.grounded or row~=by then break end
                        if not farmBodyClear(aim,st.y,0.002) then break end
                        local delta=aim-st.x
                        if directPhysics and env.ChliseHubVelocityTouch~=false then
                            touchInput.left=false;touchInput.right=false
                            directPhysics.vx=math.sign(delta)*math.min(2,math.abs(delta)/0.04)
                            rotation.faceTravel(directPhysics.vx)
                        else
                            touchInput.left=delta< -0.015;touchInput.right=delta>0.015
                        end
                        task.wait(0.04)
                    end
                    touchRelease()
                    after=_CHLHelpers.countItem(seedId)
                end
            end
        end
        local actual=math.max(0,after-before)
        -- Only the positive server receipt is reconciled above. A physical
        -- pickup may touch another UID; never subtract that bag delta from this pile.
        print("[LOCAL REFILL] requested",amount,"bag",before,"->",after,
            "actual",actual,"remaining",math.max(0,target-after),"response",ok and tostring(response) or "error")
        return actual,actual>0 and "inventory increased" or "pickup unconfirmed"
    end
    function _CHLHelpers.refillStand(drop)
        local x,y=math.floor(drop.x),math.floor(drop.y)
        local body=touchPosition()
        local best,dist=nil,math.huge
        -- Include the pile tile when adjacent tiles are unsupported (e.g. edge).
        -- Every candidate remains on the pile's row with verified body/floor clearance.
        for _,dx in ipairs({-1,1,0}) do
            if touchGround(x+dx,y) then
                local d=body and math.abs(body.x-(x+dx+0.5)) or 0
                if d<dist then best={x=x+dx,y=y};dist=d end
            end
        end
        return best
    end
    local function startSeedRefill()
        if not plantOn or not seedId or not roamOn
            or os.clock()<refillRetryAt then return false,"cooldown or disabled" end
        if _CHLHelpers.countItem(seedId)>0 then return false,"plant carried seeds first" end
        -- With low soil Rotation deliberately drops the seed excess; a
        -- refill would pick the pile back up and loop drop <-> refill.
        -- Harvest (1 seed per tree) supplies the last few spots instead.
        -- Plant-only (harvest OFF): no harvest to supply the last seeds, so the
        -- pile at the Drop Seed point MUST be a valid refill source. Keep refill
        -- disabled only when harvest is ON (harvest supplies seed as before).
        if not hasPlantWork(true) then return false,"no empty planting spots" end
        local drop,why=seedStashDrop()
        if not drop then return false,why end
        local state,x,y=touchPosition()
        if not state or not state.grounded then return false,"not grounded" end
        -- Preserve the ACTUAL last plant position and locked row cursor;
        -- don't force a return to an old, currently non-standable tile.
        local home=lastPlantLocation and
            touchGround(lastPlantLocation.x,lastPlantLocation.y)
            and lastPlantLocation or {x=x,y=y}
        -- A tile-verified pile must exist BEFORE changing phase or moving.
        refill={mode="pickup",home={x=home.x,y=home.y},
            started=os.clock(),attempts=0,uid=drop.uid,seed=seedId,
            target=_CHLHelpers.refillNeed()}
        phase="refill"
        print("[AUTO FARM REFILL] START | seed",seedId,
            "| pile",math.floor(drop.x),math.floor(drop.y),
            "| home",home.x,home.y,
            "| row",plantSweep.row or "-", "cursor",plantSweep.cursor or "-")
        status("REFILL | collecting saved seed, Plant cursor preserved")
        return true
    end
    local function cancelRefill(why)
        refillRetryAt=os.clock()+60
        refill=nil
        phase="plant"
        print("[AUTO FARM REFILL] Unavailable |",tostring(why),
            "| transition to Harvest/Collect")
        nextPhase("refill unavailable: "..tostring(why))
    end
    local function processRefill(run)
        if phase~="refill" or not refill then return false end
        local taskState=refill
        if taskState.seed~=seedId then
            cancelRefill("seed selection changed")
            return true
        end
        local state,x,y=touchPosition()
        if not state or not state.grounded then
            task.wait(0.2)
            return true
        end
        if taskState.mode=="pickup" and _CHLHelpers.countItem(seedId)>0 then
            taskState.mode="return"
            print("[AUTO FARM REFILL] Seed received | bag",_CHLHelpers.countItem(seedId),
                "| returning",taskState.home.x,taskState.home.y)
        end
        if taskState.mode=="return" then
            if not roamOn then
                print("[AUTO FARM REFILL] Roam OFF: resume Plant from current tile")
                refill=nil
                phase="plant"
                return true
            end
            if _CHLHelpers.countItem(seedId)<=0 then
                cancelRefill("refill not in inventory")
                return true
            end
            if x==taskState.home.x and y==taskState.home.y then
                refill=nil
                phase="plant" -- preserve locked row and cursor
                nextAction=os.clock()+0.15
                print("[AUTO FARM REFILL] RESUME Plant | last position",x,y,
                    "| row",plantSweep.row or "-","cursor",plantSweep.cursor or "-")
                status("Plant resumed after seed refill")
                return true
            end
            local moved,why=roamStep(run,nil,{
                kind="return",x=taskState.home.x,y=taskState.home.y
            })
            if moved then return true end
            if why=="blocked" then
                taskState.attempts+=1
                if taskState.attempts>=3 then
                    -- The cursor is never reset; regular Plant navigation can
                    -- still reach it from the current position.
                    print("[AUTO FARM REFILL] Return path failed; resume by route")
                    refill=nil
                    phase="plant"
                    nextAction=os.clock()+0.5
                end
            end
            return true
        end
        local drop,why=seedStashDrop()
        if not drop then
            if _CHLHelpers.countItem(seedId)>0 then
                taskState.mode="return"
            else
                cancelRefill(why or "seed pile empty")
            end
            return true
        end
        if os.clock()-taskState.started>85 then
            cancelRefill("refill travel timeout")
            return true
        end
        local dx,dy=math.floor(drop.x),math.floor(drop.y)
        -- The physical fallback can only approach a same-row pile. A seed
        -- one row above must first be reached through the existing navigator.
        if math.abs(dx-x)<=2 and dy==y
            and touchPathClear(x,dx,y) then
            -- Direct travel releases touchOwner on arrival. Reclaim it BEFORE
            -- passing touchLive to pickup; otherwise every attempt cancels at
            -- the first line without sending takeDrop or approaching the pile.
            local hooked,hookWhy=touchHook()
            if not hooked then
                status("REFILL WAIT | "..tostring(hookWhy))
                nextAction=os.clock()+0.25
                return true
            end
            local before=_CHLHelpers.countItem(seedId)
            taskState.target=_CHLHelpers.refillNeed()
            local actual,pickWhy=_CHLHelpers.pickRefillSeed(drop,taskState.target,function() return touchLive(run) end,run)
            touchUnhook()
            if actual>0 then
                taskState.attempts=0
                if _CHLHelpers.countItem(seedId)>0 then
                    taskState.mode="return"
                    print("[AUTO FARM REFILL] PICKED |",before,"->",_CHLHelpers.countItem(seedId))
                end
            else
                taskState.attempts+=1
                print("[AUTO FARM REFILL] PICKUP RETRY",taskState.attempts,
                    "| UID",drop.uid,"|",tostring(pickWhy))
            end
        else
            local stand=_CHLHelpers.refillStand(drop)
            if not stand then cancelRefill("no safe pickup stand");return true end
            local moved,reason=roamStep(run,nil,{
                kind="refill",x=stand.x,y=stand.y,uid=drop.uid
            })
            if reason=="blocked" then
                taskState.attempts+=1
                print("[AUTO FARM REFILL] Navigation retry",taskState.attempts,
                    "|",reason)
            end
        end
        if taskState.attempts>=4 then
            cancelRefill("seed pile unreachable / pickup refused")
        end
        return true
    end
    local function stop(reason)
        if active and rotation.mode=="farm" then
            rotation.resumeFarm={fg=world.fg,seed=seedId,phase=phase}
        end
        do
            local feat=(rotation.enabled and not rotation.noPNB) and "Rotasi" or "Auto Farm"
            env.ChliseHubActivityNow[feat]=nil
            env.ChliseHubNotify(feat,"Berhenti | "..tostring(reason),"warn",4)
        end
        -- Stop asynchronous navigation before cleaning up PNB services.
        active=false
        ownRun+=1
        tractor.unequip("farm stopped")
        harvestSweep.active=false
        harvestSweep.row=nil
        touchUnhook()
        if rotation.mode=="breaking" then
            local pnb=env.ChliseHubRotationPNB
            if pnb then pnb.stopPlace();pnb.stopBreak();pnb.stopCollect() end
        end
        if rotation.previousPlaceId then selectedId=rotation.previousPlaceId end
        if rotation.tookOver then
            seedId=rotation.savedFarmSeed
            farmBlockOnly=rotation.savedFarmBlockOnly==true
            farmBlockId=rotation.savedFarmBlock
            plantOn=rotation.savedPlantOn
            harvestOn=rotation.savedHarvestOn
            collectOn=rotation.savedCollectOn
            roamOn=rotation.savedRoamOn~=false
            rotation.savedRoamOn=nil
            rotation.tookOver=false
        end
        rotation.enabled=false
        rotation.noPNB=nil
        rotation.blockDropRetryAt=0
        rotation.mode="farm"
        rotation.blockId=nil
        rotation.seedDropRetryAt=0
        rotation.partialBreakRetryAt=0
        rotation.seedPlantCheckAt=0
        rotation.seedPlantAvailable=nil
        rotation.previousPlaceId=nil
        rotation.home=nil
        rotation.settleStarted=nil
        rotation.emptySince=nil
        rotation.world=nil
        rotation.waitReason=nil
        rotation.lastSupervise=nil
        rotation.lowSoil=nil
        rotation.plantSpotsLeft=nil
        rotation.seedStand=nil
        rotation.offTileSince=nil
        rotation.drainLoot=nil
        rotation.farmDropping=nil
        env.ChliseHubReservedDropTiles=nil
        rotationPlantCheckAt=0
        rotationPlantExhausted=false
        refill=nil
        nextAction=0
        if rotationToggle then
            rotationSwitching=true
            pcall(function() rotationToggle:Set(false) end)
            rotationSwitching=false
        end
        if toggle then
            switching=true
            pcall(function() toggle:Set(false) end)
            switching=false
        end
        print("[AUTO FARM] Stop reason:",tostring(reason or "requested"))
        status("OFF")
    end
    rotationRequestStop=stop
    local harvestDiscoveryBusy=false
    local function harvestDiscovery()
        if harvestDiscoveryBusy or not harvestOn then return end
        if treeData and type(punch)=="function" then return end
        harvestDiscoveryBusy=true
        task.spawn(function()
            if not treeData then
                local ok,err=pcall(findTrees)
                if not ok then warn("[FAST START] Tree:",err) end
            end
            if type(punch)~="function" then
                local ok,fn=pcall(_CHLHelpers.detectNativePunch)
                if ok and type(fn)=="function" then punch=fn end
                if not ok then warn("[FAST START] Punch:",fn) end
            end
            harvestDiscoveryBusy=false
        end)
    end
    rotation.workTick=(function()
        local pnbPriorityReported=false
        return function(run)
            repeat
                    -- PNB gets exclusive CPU priority while active.
                    -- Rotation PNB requires only its low-rate supervisor;
                    -- manual Place/Break/Collect entirely suspend Farm work.
                    task.wait(rotation.enabled and 0.08 or 0.12)
                    if not alive() or ownRun~=run then break end
                    if not _CHLHelpers.sameWorldSession(farmWorldFG) then
                        stop("World session changed | discard old navigation")
                        break
                    end
                    if guardPaused or dropPause then
                        -- Return/Guard must fully release the shared movement
                        -- owner before the return navigator takes over.
                        touchUnhook()
                        task.wait(0.5)
                        continue
                    end
                    if rotation.enabled and rotation.mode=="breaking" then
                        if not pnbPriorityReported then
                            pnbPriorityReported=true
                            print("[PNB PRIORITY] ROTATION | Farm/Roam/scan suspended")
                        end
                        rotationStep(run)
                        task.wait(0.50)
                        continue
                    end
                    if running or breakRunning or collectEnabled then
                        if not pnbPriorityReported then
                            pnbPriorityReported=true
                            print("[PNB PRIORITY] MANUAL | Farm/Roam/scan suspended")
                            status("ON (PNB PRIORITY) | Farm paused")
                        end
                        touchRelease()
                        task.wait(0.65)
                        continue
                    end
                    if pnbPriorityReported then
                        pnbPriorityReported=false
                        print("[PNB PRIORITY] RELEASED | Farm continues from saved cursor")
                    end
                    -- Retry prerequisites only when no PNB is working.
                    -- Nothing below runs during manual or Rotation PNB.
                    local now=os.clock()
                    if plantOn and not farmBlockOnly and (not seedId or not db[seedId]
                        or db[seedId].kind~="seed") and now>=nextSeedLookup then
                        nextSeedLookup=now+4
                        local options=seedInventory()
                        for _,label in ipairs(options) do
                            local candidate=tonumber(label:match("%[(%d+)%]$"))
                            if candidate and db[candidate] and db[candidate].kind=="seed" then
                                seedId=candidate
                                print("[AUTO FARM RECOVERY] Seed selected",seedId)
                                if refreshSeedChoices then
                                    pcall(refreshSeedChoices,options)
                                end
                                break
                            end
                        end
                    end
                    if harvestOn and not farmBlockOnly and (not treeData or type(punch)~="function")
                        and now>=nextHarvestLookup then
                        nextHarvestLookup=now+7
                        harvestDiscovery()
                    end
                    -- Never delay a FULL stack Rotation trigger behind
                    -- a Farm/Harvest action cooldown.
                    if rotation.enabled and rotation.mode=="farm"
                        and rotation.selectedBlock
                        and _CHLHelpers.itemMaxed(rotation.selectedBlock) then
                        if rotationStep(run) then continue end
                    end
                    if phase=="harvest" and rotation.harvestFull()
                        and (rotation.enabled or os.clock()>=(farmFullDropRetryAt or 0)) then nextAction=0 end
                    if os.clock()<nextAction then
                        touchUnhook()
                        task.wait(math.min(0.8,math.max(0.04,nextAction-os.clock())))
                        continue
                    end
                    if phase=="harvest" and (type(punch)~="function"
                        or (not treeData and next(observedTrees)==nil)) then
                        nextPhase("harvest reference not ready")
                        continue
                    end
                    if phase=="collect" and
                        type(rawget(world,"dropList"))~="function" then
                        nextPhase("dropList not ready")
                        continue
                    end
                    -- v1.0.171 (ref n4th airCheck): hung in the air >3 s on
                    -- a block edge -> short nudge the other way.
                    do
                        local st,ax,ay=touchPosition()
                        if st and not st.dead and st.grounded==false then
                            if not rotation.airAt or rotation.airTile~=tostring(ax)..","..tostring(ay) then
                                rotation.airAt=os.clock()
                                rotation.airTile=tostring(ax)..","..tostring(ay)
                            elseif os.clock()-rotation.airAt>3 then
                                rotation.airAt=nil
                                local right=preferredDir<0
                                print("[AIR STUCK] nudge",right and "right" or "left","at",ax,ay)
                                if touchHook() then
                                    touchInput.right,touchInput.left=right,not right
                                    task.wait(0.2)
                                    touchRelease()
                                end
                            end
                        else
                            rotation.airAt=nil
                        end
                    end
                    env.ChliseHubActivity((rotation.enabled and not rotation.noPNB) and "Rotasi" or "Auto Farm",
                        (rotation.enabled and rotation.mode or "farm")..":"..tostring(phase),
                        rotation.activityLabel(rotation.enabled and rotation.mode or "farm",phase))
                    -- No wall-clock cap: use confirmed drop state / safe reachability.
                    -- Cooldowns for refused pickups and failed routes remain active.
                    if rotationStep(run) then continue end
                    -- v1.0.154: plain Auto Farm drops a FULL stack at its
                    -- saved Drop point (Rotation uses PNB instead).
                    if not rotation.enabled and phase~="refill"
                        and os.clock()>=(farmFullDropRetryAt or 0) then
                        local drop=env.ChliseHubDropRuntime
                        local blockId=cropBlockId and cropBlockId()
                        local kind,itemId=nil,nil
                        if harvestOn and blockId and _CHLHelpers.countItem(blockId)>=200 then
                            kind,itemId="block",blockId
                        elseif seedId and _CHLHelpers.countItem(seedId)>=200
                            and (phase=="harvest" or not plantOn or (function()
                                if os.clock()>=(farmSpotsAt or 0) then
                                    farmSpotsAt=os.clock()+3
                                    farmSpotsNone=rotation.countPlantSpots and rotation.countPlantSpots(0)==0
                                end
                                return farmSpotsNone
                            end)()) then
                            kind,itemId="seed",seedId
                        end
                        if kind and drop and type(drop.farmDropTrip)=="function" then
                            touchUnhook()
                            local s0,hx,hy=touchPosition()
                            if s0 and s0.grounded then
                                print("[AUTO FARM FULL DROP] start",kind,"ID",itemId,
                                    "| stock",_CHLHelpers.countItem(itemId),"| home",hx,hy)
                                status("AUTO FARM | "..kind.." penuh -> drop")
                                rotation.farmDropping=true
                                local okT,doneT,whyT=pcall(drop.farmDropTrip,kind,itemId,{x=hx,y=hy})
                                rotation.farmDropping=nil
                                if not okT or not doneT then
                                    farmFullDropRetryAt=os.clock()+8
                                    warn("[AUTO FARM FULL DROP] retry in 8s |",tostring(okT and whyT or doneT))
                                    status("AUTO FARM DROP RETRY | "..tostring(okT and whyT or doneT))
                                else
                                    farmFullDropRetryAt=0
                                end
                            end
                            nextAction=os.clock()+0.25
                            continue
                        elseif kind then
                            touchUnhook()
                            status("AUTO FARM DROP WAIT | bridge Drop belum siap")
                            nextAction=os.clock()+1
                            continue
                        end
                    end
                    if not rotation.enabled and phase=="harvest" and rotation.harvestFull() then
                        touchUnhook()
                        nextAction=math.max(os.clock()+0.25,farmFullDropRetryAt or 0)
                        continue
                    end
                    if phase=="refill" then
                        processRefill(run)
                        continue
                    end
                    local acted=false
                    local plantGoal=nil
                    -- Plant and Harvest share the same action pump that runs
                    -- while walking. The main loop also services it when idle.
                    if phase=="plant" and plantOn then
                        -- Do not advance row/cursor while the previous native
                        -- placement is still awaiting confirmation.
                        plantGoal=plantPending and {
                            x=plantPending.x,y=plantPending.y,key=plantPending.key
                        } or nextPlantTarget()
                        if not plantGoal and not plantPending
                            and (not seedId or _CHLHelpers.countItem(seedId)>0) then
                            if plantSweep.row then
                                -- Row audit found missed spots. Stop movement
                                -- completely while waiting for retry window.
                                touchUnhook()
                                nextAction=math.max(os.clock()+0.15,
                                    plantSweep.auditWait or 0)
                                status("PLANT ROW WAIT | Y "..plantSweep.row..
                                    " | retry remaining spots")
                            else
                                nextPhase("every planting row audited complete")
                            end
                            acted=true
                        else
                            acted=farmStraightSweep(run,plantGoal)
                            if not acted then
                                acted=moveFarmAction(run,false)
                            end
                        end
                    elseif phase=="harvest" and harvestOn then
                        if not treeData or treeWorld~=world then findTrees() end
                        acted=farmStraightSweep(run,nil)
                        if not acted then acted=moveFarmAction(run,false) end
                    elseif phase=="collect" and collectOn then
                        acted=touchOne(run)
                    end
                    if not acted and alive() and ownRun==run then
                        if phase=="plant" and not plantOn then
                            nextPhase("plant disabled")
                            acted=true
                        elseif phase=="plant" and seedId
                            and _CHLHelpers.countItem(seedId)<=0 then
                            local more=hasPlantWork()
                            if not more then
                                print("[AUTO FARM REFILL] SKIP | no more planting spots")
                                nextPhase("all plantable world spots complete")
                            else
                                local started,why=startSeedRefill()
                                if not started then
                                    if why=="not grounded" then
                                        status("ON (WAIT) | land before seed refill")
                                        nextAction=os.clock()+0.3
                                    else
                                        print("[AUTO FARM REFILL] SKIP |",tostring(why))
                                        nextPhase("no seed refill: "..tostring(why))
                                    end
                                end
                            end
                            acted=true
                        elseif phase=="plant" and not seedId then
                            nextPhase("no seed selected")
                            acted=true
                        elseif phase=="harvest" and not harvestOn then
                            nextPhase("harvest disabled")
                            acted=true
                        elseif phase=="collect" and not collectOn then
                            nextPhase("collect disabled")
                            acted=true
                        elseif roamOn and os.clock()>=idleUntil then
                            local moved,reason=roamStep(run,plantGoal)
                            acted=moved
                            if reason=="plant-route-blocked" then
                                stop("Rute Plant terhalang X"..tostring(plantGoal and plantGoal.x)
                                    .." Y"..tostring(plantGoal and plantGoal.y)
                                    .." | Direct dan jalur fisik gagal; tile belum ditanam")
                                acted=true
                            elseif reason=="plant-confirm-wait" then
                                nextAction=os.clock()+.04
                                acted=true
                            elseif reason=="harvest-selection-wait" then
                                local remaining=math.max(0,(rotation.harvestSelectionPendingUntil or os.clock())-os.clock())
                                status("HARVEST ROW WAIT | loot settle "..math.ceil(remaining).."s")
                                nextAction=os.clock()+math.max(.05,math.min(.2,remaining))
                                acted=true
                            elseif reason=="empty" then
                                if phase=="plant" and plantGoal then
                                    finishPlantTarget(plantGoal,"no safe reachable standing path")
                                elseif (phase=="harvest" or phase=="collect")
                                    and not anyFarmLoot()
                                    and (not seedId or _CHLHelpers.countItem(seedId)<=0)
                                    and (phase~="harvest" or not harvestReadyFound) then
                                    -- Nothing to do yet: wait for tree maturity,
                                    -- inventory refill or periodic outside edits.
                                    -- No full-world route planning while idle.
                                    touchUnhook()
                                    phase=farmBlockOnly and "collect" or "harvest"
                                    nextAction=math.max(os.clock()+0.8,
                                        math.min(harvestScanAt>os.clock()
                                            and harvestScanAt or os.clock()+2.5,
                                            os.clock()+5))
                                    status("WAIT | next tree check in "..
                                        math.ceil(nextAction-os.clock()).."s")
                                else
                                    nextPhase("no reachable "..phase.." work")
                                end
                                acted=true
                            elseif reason=="blocked" and phase=="plant" and plantGoal then
                                -- Skip this tile only after the same destination
                                -- has received several safe path retries.
                                finishPlantTarget(plantGoal,"route retries exhausted")
                                acted=true
                            elseif reason=="retry" then
                                -- Keep plantSweep.cursor unchanged. The next
                                -- path search must target the SAME planting tile.
                                nextAction=os.clock()+0.25
                                acted=true
                            end
                        elseif not roamOn then
                            -- Local-only mode cannot finish a world phase.
                            status("Phase "..phase.." | Roam OFF (nearby only)")
                            task.wait(0.7)
                        end
                    end
                    if not acted and alive() and ownRun==run then
                        -- No work is executing: release all movement controls,
                        -- not just the horizontal input booleans.
                        touchUnhook()
                        status("Phase "..phase.." | searching valid work / route")
                        task.wait(0.5)
                    end
            until true
        end
    end)()

    local function start()
        if env.ChliseHubDirtProduction then
            status("Dirt Farm sedang memproduksi material")
            return false
        end
        if active then return true end
        if (farmBlockOnly and not collectOn)
            or (not farmBlockOnly and not plantOn and not harvestOn and not collectOn) then
            status("Cannot start: required Farm action is OFF")
            print("[AUTO FARM START] All feature toggles OFF")
            return false
        end
        -- In v1.0.30 missing tree metadata, native punch, or seed selection
        -- immediately reset the UI toggle. These are recoverable, so the
        -- scheduler now starts in WAIT mode and retries acquisition.
        if plantOn and not farmBlockOnly and (not seedId or not db[seedId]
            or db[seedId].kind~="seed") then
            local available=seedInventory()
            if #available>0 then
                local candidate=tonumber(available[1]:match("%[(%d+)%]$"))
                if candidate and db[candidate] and db[candidate].kind=="seed" then
                    seedId=candidate
                end
            end
        end
        harvestDiscovery() -- scan separately; Plant need not wait
        local hasDrops=type(rawget(world,"dropList"))=="function"
        print("[AUTO FARM START] Ready to run | seed",seedId or "WAIT",
            "stock",seedId and _CHLHelpers.countItem(seedId) or "unknown",
            "| tree metadata",treeData~=nil,
            "| native punch",type(punch)=="function",
            "| drops",hasDrops,
            "| PNB busy",running or breakRunning,
            "| Auto Drop pause",dropPause)
        if not seedId and plantOn then
            print("[AUTO FARM START] Plant waiting: select a seed or refresh inventory")
        end
        if harvestOn and (not treeData or type(punch)~="function") then
            print("[AUTO FARM START] Harvest waiting: retry tree/punch discovery")
        end
        if collectOn and not hasDrops then
            print("[AUTO FARM START] Collect waiting: dropList unavailable")
        end
        -- Snapshot only the chosen crop already present BEFORE Farm starts.
        -- This distinguishes old trees from newly planted ones in diagnostics.
        existingCropAtStart={}
        local existingCount=0
        if seedId then
            for y=0,world.h-1 do
                local row=world.fg[y]
                if type(row)=="table" then
                    for x=0,world.w-1 do
                        if row[x]==seedId then
                            existingCropAtStart[y*world.w+x]=true
                            existingCount+=1
                        end
                    end
                end
            end
        end
        print("[AUTO FARM EXISTING CROP] seed",seedId or "-",
            "| same-seed trees before Plant",existingCount,
            "| block",cropBlockId() or "unknown")
        active=true
        farmWorldFG=rawget(world,"fg")
        ownRun+=1
        local run=ownRun
        local resume=rotation.resumeFarm
        phase=resume and resume.fg==world.fg and resume.seed==seedId
            and ((resume.phase=="plant" and plantOn)
                or (resume.phase=="harvest" and harvestOn)
                or (resume.phase=="collect" and collectOn)) and resume.phase
            or (farmBlockOnly and "collect"
                or ((plantOn and seedId) and "plant"
                or (harvestOn and "harvest" or (collectOn and "collect" or "plant"))))
        rotation.resumeFarm=nil
        refill=nil
        refillRetryAt=0
        harvestScanAt=0
        harvestUnreachableUntil=0
        harvestScanSeed=seedId
        harvestReadyFound=false
        orderedHarvestGoal=nil
        lastPlantLocation=nil
        nextSeedLookup=0
        nextHarvestLookup=0
        plantPending=nil
        plantSweep.pending={};plantSweep.inflight={}
        harvestPending=nil
        harvestSweep.active=false
        harvestSweep.row=nil
        plantRetries={}
        resetPlantSweep()
        preferredDir=1
        idleUntil=0
        planted,harvested=0,0
        touchCount=0
        nextAction=0
        print("[AUTO FARM ROW SWEEP v1.0.30] Active | Plant Y-row sweep | Roam",roamOn,"| session",run)
        status("ON | Full-world phase "..phase)
        task.spawn(function()
            local ok,err=pcall(function()
                while alive() and ownRun==run do rotation.workTick(run) end
            end)
            if ownRun==run then touchUnhook() end
            if not ok then warn("[AUTO FARM ERROR]",err) end
            if active and ownRun==run then
                stop(not ok and "loop error" or
                    (env.ChliseHubFarmGeneration~=gen and "replaced by another hub"
                        or "loop ended"))
            end
        end)
        return true
    end
    -- Register guard: Build Farm + Rotation UI in its OWN function proto.
    -- A do-block still shares a function's peak register allocation;
    -- this separate function gives its 17 UI locals a separate budget.
    -- WindUI event callbacks retain their captured selection controls.
    local function buildFarmRotationUI()
    local tab=Window:Tab({Title="Auto Farm",Icon="sprout"})
    local group=tab:Section({Title="Plant / Harvest / Collect",Box=true,Opened=true})
    statusUI=group:Paragraph({Title="Status Auto Farm",Desc="OFF"})
    local choices=itemChoices(true,true,seedId)
    -- Prefer a seed at first load. Blocks are available but never selected
    -- silently instead of an existing seed.
    table.sort(choices,function(a,b)
        local ia=tonumber(tostring(a):match("%[(%d+)%]$"))
        local ib=tonumber(tostring(b):match("%[(%d+)%]$"))
        local sa=ia and db[ia] and db[ia].kind=="seed" or false
        local sb=ib and db[ib] and db[ib].kind=="seed" or false
        if sa~=sb then return sa end
        return a<b
    end)
    local seedRefreshing=false
    local function parseSeedChoice(v)
        local value=v
        if type(v)=="table" then
            value=v.Value or v[1] or v.Selected
        end
        local id=tonumber(tostring(value or ""):match("%[(%d+)%]$"))
        return id and db[id] and id or nil
    end
    local function makeSeedDropdown(values)
        return group:Dropdown({
            Title="Item Auto Farm (Seed / Block)",
            Desc="Seed = Plant + Harvest + Collect; Block = Collect only",
            Values=#values>0 and values or {"(refresh items)"},
            Value=(function()
                local wanted=farmBlockOnly and farmBlockId or seedId
                for _,entry in ipairs(values) do
                    if parseSeedChoice(entry)==wanted then return entry end
                end
                return values[1] or "(refresh items)"
            end)(),
            Callback=function(v)
                if seedRefreshing then return end
                local id=parseSeedChoice(v)
                if id then
                    farmBlockOnly=db[id].kind~="seed"
                    farmBlockId=farmBlockOnly and id or nil
                    seedId=farmBlockOnly and nil or id
                    config.Farm.seedId=seedId
                    config.Farm.blockId=farmBlockId
                    config.Farm.blockOnly=farmBlockOnly
                    print("[AUTO FARM ITEM]",id,farmBlockOnly and "BLOCK COLLECT" or "SEED FARM")
                end
            end
        })
    end
    seedDropdown=makeSeedDropdown(choices)
    if choices[1] then
        local wanted=farmBlockOnly and farmBlockId or seedId
        local found=false
        for _,entry in ipairs(choices) do
            if parseSeedChoice(entry)==wanted then found=true;break end
        end
        if not found then
            local id=parseSeedChoice(choices[1])
            farmBlockOnly=id and db[id].kind~="seed" or false
            farmBlockId=farmBlockOnly and id or nil
            seedId=not farmBlockOnly and id or nil
        end
    end
    refreshSeedChoices=function(precomputed)
        local list=precomputed or itemChoices(true,true,seedId or farmBlockId)
        table.sort(list,function(a,b)
            local ia=tonumber(tostring(a):match("%[(%d+)%]$"))
            local ib=tonumber(tostring(b):match("%[(%d+)%]$"))
            local sa=ia and db[ia] and db[ia].kind=="seed" or false
            local sb=ib and db[ib] and db[ib].kind=="seed" or false
            if sa~=sb then return sa end
            return a<b
        end)
        -- Preserve the selected crop if it remains available.
        local chosen=nil
        for _,entry in ipairs(list) do
            if parseSeedChoice(entry)==(farmBlockOnly and farmBlockId or seedId) then chosen=entry;break end
        end
        if not chosen then
            chosen=list[1]
            local id=chosen and parseSeedChoice(chosen) or nil
            farmBlockOnly=id and db[id].kind~="seed" or false
            farmBlockId=farmBlockOnly and id or nil
            seedId=not farmBlockOnly and id or nil
        end
        local shown=#list>0 and list or {"(refresh seed)"}
        seedRefreshing=true
        local updated=false
        if seedDropdown then
            -- WindUI builds expose different Refresh signatures.
            updated=pcall(function()
                seedDropdown:Refresh({Values=shown,Value=chosen or shown[1]})
            end)
            if not updated then
                updated=pcall(function() seedDropdown:Refresh(shown) end)
            end
            if updated and chosen then
                pcall(function() seedDropdown:Set(chosen) end)
            end
        end
        if not updated then
            -- Some WindUI builds do not support Refresh at all.
            -- Recreate the selector instead of silently doing nothing.
            if seedDropdown then
                pcall(function() seedDropdown:Destroy() end)
            end
            local ok,newDropdown=pcall(makeSeedDropdown,list)
            if ok then
                seedDropdown=newDropdown
                updated=true
            else
                warn("[AUTO FARM SEEDS] Dropdown rebuild failed:",newDropdown)
            end
        end
        seedRefreshing=false
        print("[AUTO FARM SEEDS REFRESH] options",#list,
            "| selected",seedId or "none","| UI",updated)
        status((updated and "Seed list refreshed | " or "Seed list UI failed | ")..
            #list.." items | selected "..tostring(seedId or farmBlockId or "none"))
        return updated
    end
    group:Button({Title="Refresh Farm Items (Seed + Block)",Callback=function()
        local ok,result=pcall(refreshSeedChoices)
        if not ok then
            warn("[AUTO FARM SEEDS REFRESH ERROR]",result)
            status("Seed refresh error | "..tostring(result))
        end
    end})
    group:Toggle({Title="Auto Plant",Value=plantOn,Callback=function(v)
        plantOn=v;config.Farm.plantOn=v end})
    group:Toggle({Title="Auto Harvest",Value=harvestOn,Callback=function(v)
        harvestOn=v;config.Farm.harvestOn=v end})
    group:Toggle({Title="Auto Roam (Safe Walk)",Value=roamOn,
        Desc="Full-map scan; route to real harvest, plant or drop goals via walks, jumps, falls, gaps and narrow stairs",
        Callback=function(v)
            roamOn=v;config.Farm.roamOn=v
            if not v then touchUnhook() end
        end})
    group:Toggle({Title="Auto Collect (Touch)",Value=collectOn,
        Desc="Walk only to nearby visible drops on safe ground; never request takeDrop",
        Callback=function(v)
            collectOn=v;config.Farm.collectOn=v
            if not v then touchUnhook() end
        end})
    -- v1.0.152: shared preflight for Rotasi AND Auto Farm biasa
    rotation.preflight=function(mode)
                -- premium.14 PREFLIGHT: check what Rotation needs and notify
                -- (any ❌ blocks the toggle; ⚠️ = advice only).
                local badOut=0
                do
                    local okPF,errPF=pcall(function()
                        local lines,bad,warnN={},0,0
                        local function add(kind,text)
                            lines[#lines+1]=kind.." "..text
                            if kind=="❌" then bad+=1 elseif kind=="⚠️" then warnN+=1 end
                        end
                        local wk=refs.worldKey()
                        local saved=rotation.dropConfig()
                        local pts=type(saved)=="table" and saved.world==wk and type(saved.points)=="table" and saved.points or {}
                        -- seed
                        if mode~="Rotasi" and not plantOn then
                            -- Auto Farm without Plant: seed not required
                        elseif not seedId or not db[seedId] then add("❌","Seed belum dipilih")
                        else
                            local n=_CHLHelpers.countItem(seedId)
                            add(n>0 and "✅" or "⚠️",("Seed %s | di tas %d"):format(tostring(db[seedId].name or seedId),n))
                        end
                        -- block
                        local bid=cropBlockId and cropBlockId()
                        if mode~="Rotasi" then
                            -- Auto Farm biasa: no PNB block needed
                        elseif not bid then add("❌","Block hasil panen tidak terbaca (pilih seed)")
                        else add("✅",("Block PNB %s | stok %d"):format(tostring(db[bid] and db[bid].name or bid),_CHLHelpers.countItem(bid))) end
                        -- drop seed point
                        local sp=pts.seed
                        if type(sp)~="table" then add("⚠️","Titik Drop Seed belum disimpan di world ini")
                        else
                            local dx0,dy0=sp.dropX or sp.x or -1,sp.dropY or sp.y or -1
                            local fx,fy,fn=0,0,0
                            if seedId then
                                for y=0,world.h-1 do for x=0,world.w-1 do
                                    if _CHLHelpers.tileAt("fg",x,y)==seedId then fx+=x;fy+=y;fn+=1 end
                                end end
                            end
                            local far=fn>0 and (math.abs(math.floor(fx/fn)-dx0)+math.abs(math.floor(fy/fn)-dy0)) or 0
                            if far>35 then
                                add("⚠️",("Titik Drop Seed X%d Y%d ~%d langkah dari tengah kebun -> refill seed bolak-balik jauh"):format(dx0,dy0,far))
                            else
                                add("✅",("Titik Drop Seed X%d Y%d"):format(dx0,dy0))
                            end
                        end
                        -- break point + distance to farm
                        local bp=pts.breakPoint
                        if mode~="Rotasi" then
                            -- Auto Farm: full block stack is dropped at Drop Block
                            local bk=pts.block
                            if harvestOn and type(bk)~="table" then
                                add("❌","Posisi Drop Block belum disimpan (block penuh 200 di-drop ke sana)")
                            elseif type(bk)=="table" then
                                add("✅",("Posisi Drop Block X%d Y%d"):format(bk.dropX or bk.x or -1,bk.dropY or bk.y or -1))
                            end
                        elseif type(bp)~="table" or not bp.x then
                            add("❌","Posisi Break (PNB) belum disimpan di world ini")
                        else
                            local sx,sy,n=0,0,0
                            if seedId then
                                for y=0,world.h-1 do for x=0,world.w-1 do
                                    if _CHLHelpers.tileAt("fg",x,y)==seedId then sx+=x;sy+=y;n+=1 end
                                end end
                            end
                            if n>0 then
                                local cx,cy=math.floor(sx/n),math.floor(sy/n)
                                local dist=math.abs(cx-bp.x)+math.abs(cy-bp.y)
                                add(dist>35 and "⚠️" or "✅",("Posisi Break X%d Y%d | jarak ke tengah kebun (X%d Y%d) ~%d langkah%s")
                                    :format(bp.x,bp.y,cx,cy,dist,dist>35 and " -> pindahkan lebih ke tengah" or ""))
                            else
                                add("✅",("Posisi Break X%d Y%d"):format(bp.x,bp.y))
                            end
                            -- piles too close to break point
                            for _,name in ipairs({"seed","block","block2"}) do
                                local q=pts[name]
                                local qx,qy=type(q)=="table" and (q.dropX or q.x),type(q)=="table" and (q.dropY or q.y)
                                if type(qx)=="number" and type(qy)=="number"
                                    and math.max(math.abs(qx-bp.x),math.abs(qy-bp.y))<=2 then
                                    add("⚠️",("Tumpukan drop %s (X%d Y%d) terlalu dekat Posisi Break; Collect PNB bisa mengambilnya"):format(name,qx,qy))
                                end
                            end
                        end
                        if not roamOn then add(mode=="Rotasi" and "❌" or "⚠️","Auto Roam OFF") end
                        if mode~="Rotasi" and not (plantOn or harvestOn or collectOn) then add("❌","Plant/Harvest/Collect semua OFF") end
                        local spots=rotation.countPlantSpots and rotation.countPlantSpots(1) or 1
                        if spots==0 then add("⚠️","Tempat tanam kosong 0 (kebun penuh) -> langsung Harvest") end
                        badOut=bad
                        local title=bad>0 and (mode.." | ❌ "..bad.." masalah") or
                            (warnN>0 and (mode.." siap | ⚠️ "..warnN.." saran") or (mode.." siap ✅"))
                        print("[PREFLIGHT]",title)
                        for _,l in ipairs(lines) do print("[PREFLIGHT]",mode,"|",l) end
                        local short={}
                        for _,l in ipairs(lines) do
                            if l:sub(1,3)~="✅" then short[#short+1]=l end
                        end
                        pcall(function()
                            WindUI:Notify({Title=title,
                                Content=#short>0 and table.concat(short,"\n") or "Semua syarat terpenuhi",
                                Duration=#short>0 and 10 or 4})
                        end)
                    end)
                    if not okPF then warn("[PREFLIGHT] error",errPF) end
                end
                return badOut
    end
    toggle=group:Toggle({Title="Run Auto Farm",Value=false,
        Desc="Manual Plant -> Collect -> Harvest | Rotation ada di tab terpisah",
        Callback=function(v)
            if switching then return end
            if v then
                if not rotation.enabled and rotation.preflight("Auto Farm")>0 then
                    status("Syarat belum lengkap (lihat notif)")
                    switching=true
                    pcall(function() toggle:Set(false) end)
                    switching=false
                    return
                end
                -- v1.0.155: Auto Farm = the Rotation engine (same plant /
                -- harvest / collect / seed trips) WITHOUT PNB; Plant and
                -- Harvest toggles are respected; full block -> Drop Block.
                if env.ChliseHubFarmAsRotation~=false and seedId and db[seedId]
                    and not farmBlockOnly then
                    local bid=cropBlockId and cropBlockId()
                    if bid then
                        rotation.savedFarmSeed=seedId
                        rotation.savedFarmBlockOnly=farmBlockOnly
                        rotation.savedFarmBlock=farmBlockId
                        rotation.savedPlantOn=plantOn
                        rotation.savedHarvestOn=harvestOn
                        rotation.savedCollectOn=collectOn
                        rotation.savedRoamOn=roamOn
                        rotation.tookOver=true
                        roamOn=true
                        rotation.selectedSeed=seedId
                        rotation.selectedBlock=bid
                        rotation.noPNB=true
                        rotation.enabled=true
                        rotation.mode="farm"
                        rotation.blockId=nil
                        rotation.threshold=200
                        rotation.seedDropRetryAt=0
                        rotation.partialBreakRetryAt=0
                        rotation.seedPlantCheckAt=0
                        rotation.seedPlantAvailable=nil
                        rotation.blockDropRetryAt=0
                        rotationPlantCheckAt=0
                        rotationPlantExhausted=false
                        print("[AUTO FARM] mode ROTATION ENGINE (no PNB) | plant",plantOn,
                            "| harvest",harvestOn,"| collect",collectOn,"| block",bid)
                    end
                end
                local ok,started=pcall(start)
                if not ok then
                    warn("[AUTO FARM START ERROR]",started)
                    status("START ERROR | "..tostring(started))
                end
                if not ok or started~=true then
                    switching=true
                    pcall(function() toggle:Set(false) end)
                    switching=false
                else
                    print("[AUTO FARM UI] Toggle ON | phase",phase)
                end
            else stop("UI toggle OFF") end
        end})
    -- Dedicated Rotation tab with independent ON/OFF control.
    local rotationTab=Window:Tab({Title="Auto Rotation",Icon="repeat"})
    local rotationGroup=rotationTab:Section({
        Title="Plant / Harvest / Break + Collect",Box=true,Opened=true})
    rotationGroup:Paragraph({Title="Rotation Setup",
        Desc="Pilih Seed dan Block khusus Rotation. Simpan Posisi Break serta Grid Place/Break. Pilihan Auto Farm tidak digunakan oleh Rotation."})
    local function parseRotationItem(v)
        if type(v)=="table" then v=v.Value or v[1] or v.Selected end
        return tonumber(tostring(v or ""):match("%[(%d+)%]$"))
    end
    local rotSeedList=seedInventory()
    local chosenSeed
    for _,label in ipairs(rotSeedList) do
        if parseRotationItem(label)==rotation.selectedSeed then chosenSeed=label;break end
    end
    local rotSeedDrop=rotationGroup:Dropdown({
        Title="Rotation Seed (Plant / Harvest)",
        Values=#rotSeedList>0 and rotSeedList or {"(refresh seeds)"},
        Value=chosenSeed or rotSeedList[1] or "(refresh seeds)",
        SearchBarEnabled=true,
        MenuWidth=250,
        Callback=function(v)
            local id=parseRotationItem(v)
            if id and db[id] and db[id].kind=="seed" then
                rotation.selectedSeed=id
                config.Rotation.seedId=id
            end
        end})
    if not chosenSeed and rotSeedList[1] then
        rotation.selectedSeed=parseRotationItem(rotSeedList[1])
    end
    local function rotationBlockChoices()
        local pair=rotation.selectedSeed and rotation.selectedSeed-1
        if not (pair and db[pair] and db[pair].kind~="seed") then pair=nil end
        return itemChoices(false,true,pair)
    end
    local rotBlockList=rotationBlockChoices()
    local preferred=rotation.selectedSeed and rotation.selectedSeed-1
    if not (rotation.selectedBlock and db[rotation.selectedBlock]
        and db[rotation.selectedBlock].kind~="seed") then
        rotation.selectedBlock=(preferred and db[preferred] and db[preferred].kind~="seed")
            and preferred or (rotBlockList[1] and parseRotationItem(rotBlockList[1]) or nil)
    end
    local chosenBlock=nil
    for _,label in ipairs(rotBlockList) do
        if parseRotationItem(label)==rotation.selectedBlock then chosenBlock=label end
    end
    local rotBlockDrop=rotationGroup:Dropdown({
        Title="Rotation Block (Auto Place / Break)",
        Values=#rotBlockList>0 and rotBlockList or {"(refresh blocks)"},
        Value=chosenBlock or rotBlockList[1] or "(refresh blocks)",
        SearchBarEnabled=true,
        MenuWidth=250,
        Callback=function(v)
            local id=parseRotationItem(v)
            if id and db[id] and db[id].kind~="seed" then
                rotation.selectedBlock=id
                config.Rotation.blockId=id
            end
        end})
    rotationGroup:Button({Title="Refresh Rotation Items",Callback=function()
        local seeds=seedInventory()
        local blocks=rotationBlockChoices()
        local function update(control,items,selectedId,placeholder)
            if not control then return end
            local list=#items>0 and items or {placeholder}
            local chosen=nil
            for _,entry in ipairs(items) do
                if parseRotationItem(entry)==selectedId then
                    chosen=entry
                    break
                end
            end
            -- WindUI 1.6.66 expects a FLAT VALUES ARRAY, not {Values=list}.
            -- Passing the config-shaped table creates a blank dropdown popup.
            local ok,err=pcall(function()
                control:Refresh(list)
                if chosen then control:Select(chosen) end
            end)
            if not ok then warn("[ROTATION REFRESH ERROR]",err) end
            return ok
        end
        local seedOK=update(rotSeedDrop,seeds,rotation.selectedSeed,
            "(refresh seeds)")
        local blockOK=update(rotBlockDrop,blocks,rotation.selectedBlock,
            "(refresh blocks)")
        print("[ROTATION ITEMS]",seedOK and "seed OK" or "seed FAILED",
            blockOK and "block OK" or "block FAILED",
            "| seeds",#seeds,"blocks",#blocks,
            "| selected",rotation.selectedSeed,rotation.selectedBlock)
    end})
    rotationToggle=rotationGroup:Toggle({
        Title="Run Auto Rotation",
        Value=false,
        Desc="OFF membatalkan semua sesi Farm, perjalanan, Break dan Collect yang dimulai oleh Rotation.",
        Callback=function(on)
            if rotationSwitching then return end
            if on then
                if active then stop("Switch Farm to Rotation") end
                if not rotation.selectedSeed or not rotation.selectedBlock then
                    warn("[ROTATION] Pilih Seed dan Block di tab Auto Rotation")
                    stop("Rotation item missing")
                    return
                end
                rotation.savedFarmSeed=seedId
                rotation.savedFarmBlockOnly=farmBlockOnly
                rotation.savedFarmBlock=farmBlockId
                rotation.savedPlantOn=plantOn
                rotation.savedHarvestOn=harvestOn
                rotation.savedCollectOn=collectOn
                rotation.savedRoamOn=roamOn
                rotation.tookOver=true
                -- Rotation uses exactly the same Safe Walk / Platform
                -- navigation as normal Auto Farm, regardless of the
                -- separately configured Auto Farm Roam toggle.
                roamOn=true
                seedId=rotation.selectedSeed
                farmBlockOnly=false
                farmBlockId=nil
                plantOn=true;harvestOn=true;collectOn=true
                rotation.enabled=true
                rotation.mode="farm"
                rotation.blockId=nil
                rotation.threshold=200
                rotation.seedDropRetryAt=0
                rotation.partialBreakRetryAt=0
                rotation.seedPlantCheckAt=0
                rotation.seedPlantAvailable=nil
                rotationPlantCheckAt=0
                rotationPlantExhausted=false
                if rotation.preflight("Rotasi")>0 then
                    warn("[ROTATION] Syarat belum lengkap; toggle dimatikan")
                    stop("Rotation preflight failed")
                    return
                end
                local ok,started=pcall(start)
                if not ok or started~=true then
                    warn("[ROTATION] Start failed:",started)
                    stop("Rotation start failed")
                    return
                end
                print("[ROTATION] ON | roam",roamOn,
                    "| Platform-aware Farm movement | break at 200 blocks or when no seed/plant work remains")
            else
                -- OFF is a full cancellation, not merely rotation.enabled=false.
                stop("Rotation toggle OFF")
                print("[ROTATION] OFF | Farm + Rotation stopped")
            end
        end})
    rotationGroup:Paragraph({Title="Saat OFF",
        Desc="Movement dan Auto Farm ikut berhenti. Untuk Auto Farm manual, aktifkan lagi dari tab Auto Farm."})
    rotationGroup:Paragraph({Title="Kapan mulai Break",
        Desc="Block >= 200 memicu PNB. Setelah PNB: Plant dulu (seed di tas + tanah kosong), lalu Harvest. Seed dipakai Plant selama ada tanah kosong. Seed penuh 200 di-drop ke Posisi Drop Seed; seed yang masih bisa ditanam dipakai dahulu. Tile tumpukan tidak diambil Collect PNB."})
    group:Paragraph({Title="Farm cycle / Seed refill / Auto Drop",
        Desc="Plant rows -> if seeds run out and empty soil remains, collect the selected seed at saved Drop Seed and return to the last Farm position. If no seed/no soil, Harvest all mature trees already in world + new trees, then Collect. Selected full Seed/Block Auto Drop pauses and returns."})
    -- UI has its own function/register budget and operates on the current
    -- world at click time, so a stale paragraph cannot write another world.
    local function buildPNBLootZoneUI()
        local tab=rotationTab
        local box=tab:Section({Title="Abaikan Loot Area PNB",Box=true,Opened=true})
        local radius=math.clamp(math.floor(tonumber(config.Rotation.pnbIgnoreRadius) or 2),0,6)
        local coordinates=""
        local info=box:Paragraph({Title="Area PNB per World",Desc=""})
        local function refresh(message)
            local name=tostring(rawget(world,"name") or "")
            local lines={name~="" and name or "Belum masuk world"}
            for i,zone in ipairs(_CHLHelpers.pnbLootZones(false) or {}) do
                if type(zone)=="table" then
                    lines[#lines+1]=i..". X"..tostring(zone.x).." Y"..tostring(zone.y).." | radius "..tostring(zone.radius)
                end
            end
            if #lines==1 then lines[#lines+1]="Belum ada area pengecualian" end
            if message then lines[#lines+1]=message end
            info:SetDesc(table.concat(lines,"\n"))
        end
        box:Paragraph({Title="Cara Pakai",Desc="Tandai area break dan tempat jatuh loot PNB akun lain. Radius 2 mencakup 5x5 tile. Hanya collect keliling yang mengabaikan area ini; collector PNB dan refill seed tetap berjalan. Simpan area di masing-masing akun."})
        box:Slider({Title="Radius Area (tile)",Value={Min=0,Max=6,Default=radius},Step=1,Callback=function(value)
            radius=math.clamp(math.floor(tonumber(value) or 2),0,6)
            config.Rotation.pnbIgnoreRadius=radius;config.save(true)
        end})
        box:Button({Title="Tambah Area dari Posisi Sekarang",Callback=function()
            local body=_CHLHelpers.getState()
            if not body or body.dead or body.active==false then refresh("Karakter belum siap");return end
            local _,why=_CHLHelpers.addPNBLootZone(math.floor(body.x),math.floor(body.y-0.475),radius)
            refresh(why)
        end})
        box:Input({Title="Koordinat Pusat Area",Placeholder="Contoh: 10, 53",Value="",Callback=function(value)
            coordinates=tostring(value or "")
        end})
        box:Button({Title="Tambah Area dari Koordinat",Callback=function()
            local x,y=coordinates:match("^%s*(%d+)%s*[,;]%s*(%d+)%s*$")
            if not x then refresh("Isi X,Y, contoh 10,53");return end
            local _,why=_CHLHelpers.addPNBLootZone(tonumber(x),tonumber(y),radius)
            refresh(why)
        end})
        box:Button({Title="Hapus Area Terakhir World Ini",Callback=function()
            if config.Paused or _CHLHelpers.worldPickerVisible() then refresh("World belum siap");return end
            local zones=_CHLHelpers.pnbLootZones(false)
            if zones and #zones>0 then
                table.remove(zones)
                local saved=config.save(true)
                refresh(saved and "Area terakhir dihapus" or "Area dihapus; penyimpanan gagal")
            else refresh("Tidak ada area untuk dihapus") end
        end})
        box:Button({Title="Tampilkan Area World Sekarang",Callback=function() refresh() end})
        refresh()
    end
    buildPNBLootZoneUI()

    end -- buildFarmRotationUI: independent register budget
    buildFarmRotationUI()

    -- Called synchronously by Dirt Farm. Movement is shared sequentially with
    -- WorldBuilderNav, while pickups use the existing touch-only collector.
    local function produceMaterialRow(request)
        if active or rotation.enabled or env.ChliseHubDirtProduction then
            return false,"Auto Farm / Rotation sedang memakai produksi"
        end
        local saved={seed=seedId,blockOnly=farmBlockOnly,block=farmBlockId,
            phase=phase,plant=plantOn,harvest=harvestOn,collect=collectOn,roam=roamOn,
            punch=punch,nextAction=nextAction,plantPending=plantPending,
            harvestPending=harvestPending,goal=orderedHarvestGoal,dir=preferredDir,
            plantSweep=table.clone(plantSweep),harvestSweep=table.clone(harvestSweep),
            rotation=table.clone(rotation),drop=env.ChliseHubSavedAutoDrop,
            place=selectedId,fg=farmWorldFG,pnbHome=env.ChliseHubPNBHome}
        local productionWorld=refs.worldKey()
        local productionFG=world.fg
        ownRun+=1
        local run=ownRun
        local function live()
            return ownRun==run and env.ChliseHubFarmGeneration==gen
                and refs.worldKey()==productionWorld and world.fg==productionFG and request.live()
        end
        local session={run=run,live=live,generation=gen,material=request.material,
            goal=math.clamp(math.floor(tonumber(request.target) or 200),1,200)}
        env.ChliseHubDirtProduction=session
        rotation.rowPlans={}
        rotation.resumeFarm=nil
        seedId=request.seedId;farmBlockOnly=false;farmBlockId=nil
        plantOn=true;harvestOn=true;collectOn=true;roamOn=true
        punch=request.punch or punch
        farmWorldFG=productionFG
        plantPending=nil;harvestPending=nil;orderedHarvestGoal=nil
        nextAction=0;harvestScanAt=0
        resetPlantSweep()
        harvestSweep.active=false;harvestSweep.row=nil
        harvestSweep.serpCeil=nil;harvestSweep.serpRow=nil;harvestSweep.serpDir=nil
        local engine=env.ChliseHubRotationPNB
        local ok,result,reason=pcall(function()
            if not seedId or not db[seedId] or db[seedId].kind~="seed"
                or cropBlockId()~=request.material then return false,"Seed pasangan material tidak sesuai" end
            -- A production lane must already have its whole walking floor.
            local row
            for y=0,world.h-2 do
                local supported,useful=0,0
                for x=2,world.w-3 do
                    if touchGround(x,y) then
                        supported+=1
                        if plantSpot(x,y) or _CHLHelpers.tileAt("fg",x,y)==seedId then useful+=1 end
                    end
                end
                if supported==world.w-4 and useful>0 then row=y;break end
                if y%10==9 then task.wait() end
            end
            if not row then return false,"Belum ada baris teratas dengan lantai lengkap untuk produksi" end
            session.row=row
            request.setRow(row)
            local cfg=saved.drop and saved.drop.world==productionWorld and table.clone(saved.drop) or {world=productionWorld}
            cfg.points=table.clone(cfg.points or {})
            cfg.points.breakPoint=nil
            session.dropConfig=cfg
            local function safePoint(x,y,resuming)
                if not touchGround(x,y) then return false end
                local keys={}
                for _,o in pairs(breakSelected) do keys[o.dx..":"..o.dy]=true end
                for _,o in pairs(selectedOffsets) do if not keys[o.dx..":"..o.dy] then return false end end
                for _,offsets in ipairs({selectedOffsets,breakSelected}) do
                    for _,o in pairs(offsets) do
                        local tx,ty=x+o.dx,y+o.dy
                        if tx<0 or tx>=world.w or ty<0 or ty>=world.h or (tx==x and ty==y) then return false end
                        local f,b=_CHLHelpers.tileAt("fg",tx,ty),_CHLHelpers.tileAt("bg",tx,ty)
                        if f~=0 and not (resuming and f==request.material) then return false end
                        if b~=0 or not _CHLHelpers.canBuild(tx,ty) then return false end
                    end
                end
                return true
            end
            local function pickPoint()
                local _,nearX=touchPosition()
                local best,distance=nil,math.huge
                for x=1,world.w-2 do
                    if safePoint(x,row,false) and math.abs(x-(nearX or 0))<distance then
                        best,distance={x=x,y=row},math.abs(x-(nearX or 0))
                    end
                end
                return best
            end
            local old=type(request.cycle)=="table" and request.cycle or {}
            local resumingPNB=old.phase=="pnb" and old.pnbPoint and safePoint(old.pnbPoint.x,old.pnbPoint.y,true)
            local pendingPNB=resumingPNB==true
            cfg.points.breakPoint=resumingPNB and old.pnbPoint or pickPoint()
            rotation.enabled=true;rotation.noPNB=nil;rotation.mode=resumingPNB and "goBreak" or "farm"
            rotation.selectedSeed=seedId;rotation.selectedBlock=request.material
            rotation.blockId=resumingPNB and request.material or nil
            rotation.previousPlaceId=resumingPNB and saved.place or nil
            rotation.threshold=200;rotation.world=productionWorld;rotation.tookOver=false
            rotation.navFails=0;rotation.settleStarted=nil;rotation.waitStarted=nil;rotation.waitReason=nil
            rotation.seedPlantCheckAt=0;rotation.seedPlantAvailable=nil;rotation.partialBreakRetryAt=0
            rotation.seedDropRetryAt=0;rotation.blockDropRetryAt=0
            rotationPlantCheckAt=0;rotationPlantExhausted=false
            phase=old.engine=="rotation" and ({plant=true,harvest=true,collect=true})[old.phase] and old.phase or "plant"
            local savedAt,reportAt=0,0
            local function save(force)
                if not force and os.clock()-savedAt<1 then return end
                savedAt=os.clock()
                if request.setCycle then request.setCycle({engine="rotation",mode="rotation",
                    phase=rotation.mode~="farm" and "pnb" or phase,
                    rotationMode=rotation.mode,pnbPoint=cfg.points.breakPoint,row=row},force) end
            end
            while live() do
                request.wait()
                if not live() then break end
                if rotation.mode=="farm" then pendingPNB=false end
                -- Keep building material before the normal full-stack PNB handoff.
                if _CHLHelpers.countItem(request.material)>=session.goal
                    and not pendingPNB and rotation.mode~="breaking" then
                    save(true)
                    return true
                end
                if not rotation.enabled then return false,"Rotasi produksi berhenti; lihat status rotasi" end
                if rotation.mode=="farm" and (not cfg.points.breakPoint or cfg.points.breakPoint.y~=row) then
                    cfg.points.breakPoint=pickPoint()
                end
                if os.clock()-reportAt>=2 then
                    reportAt=os.clock()
                    request.status("DF ROTASI | "..rotation.mode.." / "..phase.." Y"..row..
                        " | Dirt ".._CHLHelpers.countItem(request.material).."/"..session.goal..
                        " | Seed ".._CHLHelpers.countItem(seedId))
                end
                save(false)
                rotation.workTick(run)
            end
            save(true)
            return false,"stopped"
        end)
        if live() and plantPending then
            phase="plant";nextAction=math.huge
            local deadline=os.clock()+1.5
            while live() and plantPending and os.clock()<deadline do moveFarmAction(run,false);task.wait(.04) end
        end
        touchUnhook()
        local owned=env.ChliseHubDirtProduction==session
        if owned then
            if engine then engine.stopPlace();engine.stopBreak();engine.stopCollect() end
            selectedId=saved.place
            env.ChliseHubPNBHome=saved.pnbHome
            for k in pairs(rotation) do rotation[k]=nil end
            for k,v in pairs(saved.rotation) do rotation[k]=v end
            env.ChliseHubDirtProduction=nil
            if ownRun==run then ownRun+=1 end
            seedId,farmBlockOnly,farmBlockId=saved.seed,saved.blockOnly,saved.block
            phase,plantOn,harvestOn,collectOn,roamOn=saved.phase,saved.plant,saved.harvest,saved.collect,saved.roam
            punch,nextAction,plantPending,harvestPending=saved.punch,saved.nextAction,saved.plantPending,saved.harvestPending
            orderedHarvestGoal,preferredDir=saved.goal,saved.dir
            farmWorldFG=saved.fg
            for k in pairs(plantSweep) do plantSweep[k]=nil end
            for k,v in pairs(saved.plantSweep) do plantSweep[k]=v end
            for k in pairs(harvestSweep) do harvestSweep[k]=nil end
            for k,v in pairs(saved.harvestSweep) do harvestSweep[k]=v end
            harvestScanAt=0
        end
        if not ok then return false,tostring(result) end
        return result,reason
    end

    rotation.start=function(selectedSeed,selectedBlock)
        if active then stop("Switch Farm to Rotation") end
        if not selectedSeed or not db[selectedSeed] or db[selectedSeed].kind~="seed"
            or not selectedBlock or not db[selectedBlock] or db[selectedBlock].kind=="seed" then return false,"Pilih seed dan block rotasi" end
        rotation.selectedSeed=selectedSeed;rotation.selectedBlock=selectedBlock
        rotation.savedFarmSeed=seedId;rotation.savedFarmBlockOnly=farmBlockOnly;rotation.savedFarmBlock=farmBlockId
        rotation.savedPlantOn=plantOn;rotation.savedHarvestOn=harvestOn
        rotation.savedCollectOn=collectOn;rotation.savedRoamOn=roamOn;rotation.tookOver=true
        seedId=selectedSeed;farmBlockOnly=false;farmBlockId=nil
        plantOn=true;harvestOn=true;collectOn=true;roamOn=true
        rotation.enabled=true;rotation.mode="farm";rotation.blockId=nil;rotation.threshold=200
        rotation.seedDropRetryAt=0;rotation.partialBreakRetryAt=0;rotation.seedPlantCheckAt=0;rotation.seedPlantAvailable=nil
        rotationPlantCheckAt=0;rotationPlantExhausted=false
        observedTrees={};existingCropAtStart={};treeData=nil;treeWorld=nil;harvestScanAt=0
        table.clear(unreachable.tiles);table.clear(unreachable.rows);table.clear(failedEdges);table.clear(edgeFailures)
        local ok,started=pcall(start)
        if not ok or started~=true then stop("Rotation start failed");return false,tostring(started) end
        return true
    end
    env.ChliseHubFarmRuntime={
        startRotation=rotation.start,
        mode=function() return rotation.mode end,
        resetWorld=function()
            if active then stop("World refresh") end
            treeData=nil;treeWorld=nil;observedTrees={};existingCropAtStart={}
            harvestScanAt=0;orderedHarvestGoal=nil
            debitedPlantTiles[world]=nil
            table.clear(unreachable.tiles);table.clear(unreachable.rows)
            table.clear(failedEdges);table.clear(edgeFailures)
            resetPlantSweep()
        end,
        worldSnapshot=function(selectedSeed)
            local id=selectedSeed or seedId
            local result={world=tostring(rawget(world,"name") or ""),phase=phase,mode=rotation.mode,
                running=active,plantable=0,ready=0,growing=0,unknown=0,loot=0,stash=0,
                carriedSeeds=id and _CHLHelpers.countItem(id) or 0,blocks=id and _CHLHelpers.countItem(id-1) or 0,
                observedAt=os.clock(),nextMaturity=nil}
            if not id or not db[id] then return result end
            local previous=seedId;seedId=id
            for y=0,world.h-2 do
                for x=0,world.w-1 do
                    local fg=_CHLHelpers.tileAt("fg",x,y)
                    if fg==id then
                        local state,remaining=treeStatus(x,y)
                        if state=="ready" then result.ready+=1
                        elseif state=="growing" then
                            result.growing+=1
                            if remaining then result.nextMaturity=math.min(result.nextMaturity or math.huge,os.clock()+remaining) end
                        else result.unknown+=1 end
                    elseif fg==0 and plantSpot(x,y) then result.plantable+=1 end
                end
                if y%8==7 then task.wait() end
            end
            seedId=previous
            local cfg=env.ChliseHubSavedAutoDrop
            local point=cfg and cfg.world==refs.worldKey() and cfg.points and cfg.points.seed
            local fn=rawget(world,"dropList")
            local ok,list=pcall(function() return type(fn)=="function" and fn() or nil end)
            if ok and type(list)=="table" then
                for _,d in pairs(list) do
        if _CHLHelpers.isHiddenCollectDrop(d) then continue end
                    if type(d)=="table" and (tonumber(d.n) or 0)>0 and not d.pending and not d.taking and not d.display
                        and (touchCooldown[d.uid] or 0)<=os.clock() then
                        if point and d.id==id and type(d.x)=="number" and type(d.y)=="number"
                            and math.abs(math.floor(d.x)-(point.dropX or point.x))<=1
                            and math.abs(math.floor(d.y)-(point.dropY or point.y))<=1 then result.stash+=d.n end
                        -- Multiworld scheduling must use the same stock-only
                        -- policy as rotation travel; gems alone are not work.
                        if (d.id==id or d.id==id-1)
                            and not _CHLHelpers.roamLootExcluded(d)
                            and not reservedAutoDropPile(d) and _CHLHelpers.countItem(d.id)<200 then result.loot+=1 end
                    end
                end
            end
            result.usable=result.plantable+result.ready+result.growing+result.unknown>0
            return result
        end,
        approachEventNPC=function(nx,ny,reach,callerLive)
            local body=touchPosition()
            if not body then return false,"Posisi karakter belum siap" end
            local function inReach(state)
                return (state.x-(nx+0.5))^2+(state.y-(ny+0.475))^2<=(reach-0.25)^2
            end
            if body.grounded and inReach(body) then return true end
            local candidates={}
            local radius=math.ceil(reach)
            for y=math.max(0,ny-radius),math.min(world.h-2,ny+radius) do
                for x=math.max(0,nx-radius),math.min(world.w-1,nx+radius) do
                    local hypothetical={x=x+0.5,y=y+0.999}
                    if touchGround(x,y) and inReach(hypothetical) then
                        candidates[#candidates+1]={x=x,y=y,
                            score=(body.x-hypothetical.x)^2+(body.y-hypothetical.y)^2}
                    end
                end
            end
            table.sort(candidates,function(a,b)
                if a.score==b.score then
                    if a.y==b.y then return a.x<b.x end
                    return a.y<b.y
                end
                return a.score<b.score
            end)
            if #candidates==0 then
                return false,"Tidak ada lantai aman dalam jangkauan NPC X"..nx.." Y"..ny..
                    " | posisi sekarang "..math.floor(body.x)..","..math.floor(body.y-0.475)
            end
            local reason
            for i=1,math.min(4,#candidates) do
                if not callerLive() then return false,"Perjalanan NPC dibatalkan" end
                local point=candidates[i]
                print("[CH EVENT] Posisi berdiri NPC",point.x,point.y,"| kandidat",#candidates)
                local moved,why=env.ChliseHubFarmRuntime.navigate(point.x,point.y,callerLive,false)
                local current=touchPosition()
                if moved and current and current.grounded and inReach(current) then return true end
                reason=why
            end
            return false,"Lantai dekat NPC belum terjangkau: "..tostring(reason)
        end,
        collectEventStock=function(id,point,callerLive)
            if active or rotation.enabled then return false,"Farm masih berjalan" end
            if type(point)~="table" or point.world~=tostring(world.name or ""):upper() then
                return false,"Posisi stok bukan untuk world sekarang"
            end
            local origin=refs.worldKey()
            local initial=_CHLHelpers.countItem(id)
            local ok,done,why=pcall(function()
                local moved,reason=env.ChliseHubFarmRuntime.navigate(point.x,point.y,callerLive,false)
                if not moved then return false,reason end
                local deadline=os.clock()+15
                while callerLive() and refs.worldKey()==origin and os.clock()<deadline do
                    if _CHLHelpers.countItem(id)>=200 then return true end
                    local list=world.dropList()
                    local target
                    for _,drop in pairs(type(list)=="table" and list or {}) do
        if _CHLHelpers.isHiddenCollectDrop(drop) then continue end
                        if type(drop)=="table" and drop.id==id and not drop.display
                            and not drop.pending and not drop.taking and (tonumber(drop.n) or 0)>0
                            and type(drop.x)=="number" and type(drop.y)=="number"
                            and math.abs(math.floor(drop.x)-point.x)<=1
                            and math.abs(math.floor(drop.y)-point.y)<=1 then
                            target=drop;break
                        end
                    end
                    if not target then return _CHLHelpers.countItem(id)>initial,"Stok item di posisi tersimpan habis" end
                    local x,y=math.floor(target.x),math.floor(target.y)
                    if not touchGround(x,y) and touchGround(x,y+1) then y+=1 end
                    local reached,err=env.ChliseHubFarmRuntime.navigate(x,y,callerLive,false)
                    if not reached then return false,err end
                    local run=ownRun
                    local session={run=run,generation=gen}
                    session.live=function()
                        return callerLive() and ownRun==run and refs.worldKey()==origin
                    end
                    env.ChliseHubBuilderTravel=session
                    local picked,err=pcall(touchOne,run,target)
                    touchUnhook()
                    if env.ChliseHubBuilderTravel==session then env.ChliseHubBuilderTravel=nil end
                    if not picked then return false,tostring(err) end
                    task.wait(0.35)
                end
                return _CHLHelpers.countItem(id)>initial,"Pickup stok belum terkonfirmasi / dibatalkan"
            end)
            touchUnhook()
            if not ok then return false,tostring(done) end
            return done,why
        end,
        collectStoredSeed=function(id,quantity,callerLive)
            if active or rotation.enabled then return false,"Farm masih berjalan" end
            if _CHLHelpers.countItem(id)>0 then return true,"Tanam seed di tas dahulu" end
            local previousSeed,previousBlockOnly,previousBlock,previousPhase=seedId,farmBlockOnly,farmBlockId,phase
            seedId=id;farmBlockOnly=false;farmBlockId=nil;phase="collect"
            local sourceWorld=refs.worldKey()
            local ok,done,why=pcall(function()
                local target=math.max(0,math.min(200,quantity or 200))
                if target==0 then return false,"Tidak ada kebutuhan seed" end
                local attempts=0
                local deadline=os.clock()+90
                while callerLive() and refs.worldKey()==sourceWorld and _CHLHelpers.countItem(id)<=0
                    and attempts<4 and os.clock()<deadline do
                    local drop,reason=seedStashDrop()
                    if not drop then return _CHLHelpers.countItem(id)>0,reason or "Stok seed kosong" end
                    local stand=_CHLHelpers.refillStand(drop)
                    if not stand then return false,"Tidak ada pijakan aman di samping seed" end
                    local reached,err=env.ChliseHubFarmRuntime.navigate(stand.x,stand.y,callerLive,false)
                    if not reached then return false,err end
                    local run=ownRun
                    local session={run=run,generation=gen}
                    session.live=function() return callerLive() and ownRun==run and refs.worldKey()==sourceWorld end
                    env.ChliseHubBuilderTravel=session
                    local before=_CHLHelpers.countItem(id)
                    local picked,err=pcall(_CHLHelpers.pickRefillSeed,drop,target,session.live,run)
                    touchUnhook()
                    if env.ChliseHubBuilderTravel==session then env.ChliseHubBuilderTravel=nil end
                    if not picked then return false,tostring(err) end
                    if _CHLHelpers.countItem(id)<=before then attempts+=1 else attempts=0 end
                    task.wait(0.2)
                end
                return _CHLHelpers.countItem(id)>0,_CHLHelpers.countItem(id)>0 and "seed diambil" or "Pickup seed belum terkonfirmasi"
            end)
            touchUnhook()
            seedId,farmBlockOnly,farmBlockId,phase=previousSeed,previousBlockOnly,previousBlock,previousPhase
            if not ok then return false,tostring(done) end
            return done,why
        end,
        produceMaterial=produceMaterialRow,
        -- v1.0.135: CH RETURN after a world kick. Farm/Rotation stay ON
        -- (paused) so navigate() refused with "movement busy" forever and
        -- the bot never walked back (19:00:29 log). Return travel may use
        -- the navigator while it holds env.ChliseHubReturnMoving.
        releaseTouch=function() pcall(touchUnhook) end,
        -- Farm/Rotation ON: it walks to its own work after a world rejoin.
        -- v1.0.140: Dirt Farm production (DF plant/harvest/PNB) owns the
        -- movement too; CH RETURN's own walk got "movement busy" and kept
        -- everything paused after a kick (19:31:41 log).
        isActive=function()
            return active==true or rotation.enabled==true
                or env.ChliseHubDirtProduction~=nil or env.ChliseHubBuilderTravel~=nil
        end,
        navigate=function(tx,ty,callerLive,physicalOnly,routeOptions)
            if routeOptions and routeOptions.nativeJump then physicalOnly=true end
            if active or rotation.enabled or env.ChliseHubBuilderTravel then return false,"movement busy" end
            local production=env.ChliseHubDirtProduction
            if production then
                if not production.live() then return false,"production stopped" end
            else ownRun+=1 end
            local run=ownRun
            local travelWorld=refs.worldKey()
            if routeOptions and routeOptions.bounds then
                local b=routeOptions.bounds
                local body,x,y=touchPosition()
                if not body or x<b.minX or x>b.maxX or y<b.minY or y>b.maxY
                    or tx<b.minX or tx>b.maxX or ty<b.minY or ty>b.maxY then
                    return false,"Worker route outside box"
                end
            end
            local previousPhase,previousRoam=phase,roamOn
            local session={run=run,generation=gen}
            session.live=function()
                return ownRun==run and env.ChliseHubFarmGeneration==gen
                    and refs.worldKey()==travelWorld and callerLive()
                    and (not routeOptions or not routeOptions.live or routeOptions.live())
            end
            env.ChliseHubBuilderTravel=session
            phase="travel";roamOn=true
            local ok,done,why=pcall(function()
                local deadline=os.clock()+90
                local failures=0
                while session.live() and os.clock()<deadline do
                    if dropPause or guardPaused then
                        touchUnhook();task.wait(0.1)
                        continue
                    end
                    local body,x,y=touchPosition()
                    if not body then return false,"State karakter tidak tersedia" end
                    if body.grounded and x==tx and y==ty then return true end
                    local moved,reason
                    if body.grounded and y==ty and touchPathClear(x,tx,ty,world.w) then
                        local hooked,err=touchHook()
                        if not hooked then return false,err end
                        directRestore()
                        local stepX=tx
                        moved=touchMoveTo(stepX+0.5,ty,run,3+math.abs(stepX-x)*0.8)
                            and groundedCheckpoint(run,ty,stepX)
                    else
                        moved,reason=roamStep(run,nil,{kind="return",x=tx,y=ty,physicalOnly=physicalOnly,
                            workerExterior=routeOptions and routeOptions.workerExterior,
                            workerNativeJump=routeOptions and routeOptions.nativeJump,
                            bounds=routeOptions and routeOptions.bounds or routeOptions and routeOptions.localScan and {
                                minX=math.max(0,math.min(x,tx)-4),
                                maxX=math.min(world.w-1,math.max(x,tx)+4),
                                minY=math.max(0,math.min(y,ty)-4),
                                maxY=math.min(world.h-1,math.max(y,ty)+3)} or nil})
                    end
                    if routeOptions and routeOptions.nativeJump and type(reason)=="string"
                        and reason:find("worker-no-route:",1,true)==1 then return false,reason end
                    if reason=="blocked" or reason=="empty" or reason=="unavailable" then
                        failures+=1
                        if failures>=5 then return false,"Rotation navigation: "..tostring(reason) end
                    elseif moved then failures=0 end
                    task.wait(0.05)
                end
                return false,session.live() and "Rotation navigation timeout" or "Perjalanan dibatalkan"
            end)
            touchUnhook()
            if env.ChliseHubBuilderTravel==session then env.ChliseHubBuilderTravel=nil end
            phase,roamOn=previousPhase,previousRoam
            if not ok then return false,tostring(done) end
            return done,why
        end,
        stop=stop,
        generation=gen,
        workRunning=function() return active==true or rotation.enabled==true or env.ChliseHubDirtProduction~=nil end,
        running=function() return alive() end,
        phase=function() return phase end,
        seedId=function() return seedId end,
        withBuildSpeed=function(callback)
            if active or not nativeHarvestSpeedTable then return false,"build speed unavailable" end
            local previous=nativeHarvestSpeedTable.SPEED
            if type(previous)~="number" then return false,"build speed unavailable" end
            local previousTouch=env.ChliseHubVelocityTouchSpeed
            local function setSlow(slow)
                nativeHarvestSpeedTable.SPEED=slow and math.min(previous,2.5) or previous
                env.ChliseHubVelocityTouchSpeed=slow and math.min(tonumber(previousTouch) or directSpeed,2.5) or previousTouch
            end
            local ok,done,why=pcall(callback,setSlow)
            env.ChliseHubVelocityTouchSpeed=previousTouch
            nativeHarvestSpeedTable.SPEED=previous
            if not ok then return false,tostring(done) end
            return done,why
        end,
        -- Standalone Direct Nav test (no Plant/Harvest actions). Requires
        -- Auto Farm, Rotation and PNB OFF. Blocks until arrival/failure.
        directTest=function(x,y)
            x,y=tonumber(x),tonumber(y)
            if not x or not y then return false,"usage: directTest(x,y)" end
            if active or env.ChliseHubDirtProduction then return false,"matikan Auto Farm / Rotation / produksi DF dulu" end
            if running or breakRunning or collectEnabled then
                return false,"matikan PNB (Place/Break/Collect) dulu"
            end
            if env.ChliseHubMovementOwner then return false,env.ChliseHubMove.busyText() end
            if not directPhysics then return false,"Direct Nav tidak tersedia" end
            ownRun+=1
            local run=ownRun
            env.ChliseHubDirectTestRun=run
            -- Same travel Rotation uses: world route (walk/stair/fall edges)
            -- executed edge by edge with Direct Nav. Tile coordinates.
            local ok,res,why=pcall(function()
                if not roamOn then return false,"Auto Roam OFF" end
                local started,fails,lastWhy=os.clock(),0,nil
                while os.clock()-started<60 and ownRun==run do
                    local s,px,py=touchPosition()
                    if s and s.grounded and px==x and py==y then
                        return true
                    end
                    if s and not s.grounded then
                        touchRelease()
                        task.wait(0.15)
                    else
                        local moved,reason=roamStep(run,nil,{kind="return",x=x,y=y})
                        if reason=="blocked" or reason=="empty"
                            or reason=="busy" then
                            fails+=1
                            lastWhy=reason
                            print("[DIRECT TEST] retry",fails,"/5 |",reason)
                            if fails>=5 then return false,"route "..tostring(reason) end
                        elseif moved then
                            fails=0
                        end
                        task.wait(0.05)
                    end
                end
                return false,"timeout 60s"..(lastWhy and (" | last "..lastWhy) or "")
            end)
            env.ChliseHubDirectTestRun=nil
            touchUnhook()
            ownRun+=1
            if not ok then return false,tostring(res) end
            if res==true then return true,"arrived" end
            return false,why or "not arrived (no path / blocked / timeout)"
        end
    }
    print("[AUTO FARM] v1.0.198-free | Separate item lists + PNB Collector bridge | UI independent function")
    end -- initializeAutoFarmV68
    initializeAutoFarmV68()
end

-- V64 COORDINATION
-- Place + Break use phase gate; Collect is fully independent.
-- No Auto Cycle toggle or separate scheduler.
--==================================================


--==================================================
-- 12. V68 AUTO DROP (SAFE SAME-WORLD AUTO WALK)
-- Uses the native HUD.onDrop observed in k.lua / k_growblox_r3.lua.
-- Movement uses getgc().isDown and collision-aware A* (TEST16); NO teleport.
-- No forced inventory mutation or invented remote calls.
--==================================================
do
    local function initializeAutoDropV68()
    local runtime = env.ChliseHubDropRuntime
    if type(runtime) == "table" and type(runtime.stop) == "function" then
        pcall(runtime.stop)
    end
    env.ChliseHubDropGeneration = (env.ChliseHubDropGeneration or 0) + 1
    local generation = env.ChliseHubDropGeneration
    local points = { seed=nil, block=nil, breakPoint=nil }
    local enabled = false
    local busy = false
    local rotationSeedBusy = false
    local farmDropBusy = false -- v1.0.156: Auto Farm full-stack drop trip
    local rotationSeedReturn = nil
    local threshold = 200
    local dropRetryAt=0
    local tripFailures=0
    local pendingReturn=nil -- capture once, preserve through route retries
    local returningHome=false -- drop completed, returning to Farm
    local toggleRevision=0 -- invalidate an in-flight trip on OFF/ON
    local lastReadWarn=0
    local lastDropWatch=0
    local selectedDropIds = {} -- empty by default: never auto-drop an unapproved item
    local status = nil
    local control = nil
    local input = {left=false,right=false,jump=false,down=false,active=false}
    local menu, oldIsDown, wrapper
    local currentWorld = refs.worldKey()
    -- Preserve approved Drop points, selected IDs, and ON state across
    -- ChliseHub reloads in the same world/session.
    local priorDrop=env.ChliseHubSavedAutoDrop
    if type(priorDrop)=="table" and priorDrop.world==currentWorld then
        for _,k in ipairs({"seed","block","block2","breakPoint"}) do
            local p=priorDrop.points and priorDrop.points[k]
            if type(p)=="table" and p.world==currentWorld and
                ((k=="breakPoint" and type(p.x)=="number"
                    and type(p.y)=="number") or
                 (k~="breakPoint" and
                    ((type(p.dropX)=="number" and type(p.dropY)=="number")
                     or (type(p.x)=="number" and type(p.y)=="number")))) then
                if k=="breakPoint" then
                    points[k]={x=p.x,y=p.y,world=currentWorld}
                elseif type(p.dropX)=="number" and type(p.dropY)=="number" then
                    points[k]={dropX=p.dropX,dropY=p.dropY,world=currentWorld,
                        facing=p.facing}
                else
                    print("[DROP] Old point must be saved as item target:",k)
                end
            end
        end
        -- Existing default was 199; migrate it to 200 as requested.
        local remembered=tonumber(priorDrop.threshold)
        threshold=math.clamp(math.floor(remembered or 200),1,200)
        if threshold==199 then threshold=200 end
        if type(priorDrop.ids)=="table" then
            for id,chosen in pairs(priorDrop.ids) do
                id=tonumber(id)
                if id and chosen==true and type(db[id])=="table" then
                    selectedDropIds[id]=true
                end
            end
        end
        enabled=priorDrop.enabled==true
        print("[AUTO DROP RESTORE] enabled",enabled,
            "| threshold",threshold,"| positions",points.seed~=nil,points.block~=nil)
    end
    local function saveDropSettings()
        local ids={}
        for id,on in pairs(selectedDropIds) do if on then ids[id]=true end end
        local locations={}
        local liveWorld=refs.worldKey()
        for k,p in pairs(points) do
            -- Publish only points recorded in THIS world; points from a
            -- previous world must never be paired with the new world key.
            if type(p)=="table" and p.world==liveWorld then
                locations[k]={x=p.x,y=p.y,world=p.world,
                    dropX=p.dropX,dropY=p.dropY,facing=p.facing}
            end
        end
        env.ChliseHubSavedAutoDrop={
            world=liveWorld,points=locations,ids=ids,
            enabled=enabled,threshold=threshold
        }
    end
    local builderNav=false
    local function alive()
        return env.ChliseHubDropGeneration == generation
            and (enabled or builderNav or (rotationSeedBusy and rotation.enabled) or farmDropBusy)
            and (not guardPaused or env.ChliseHubReturnMoving)
    end
    local function statusUpdate(message)
        print("[V68 AUTO DROP]", message)
        env.ChliseHubActivityText("Auto Drop",message)
        if status then pcall(function() status:SetDesc(message) end) end
    end
    local function release()
        input.left=false; input.right=false; input.jump=false; input.down=false
        local phys=env.ChliseHubDirectPhysics
        if type(phys)=="table" and env.ChliseHubVelocityBuilder~=false and input.velMoving then
            phys.vx=0;input.velMoving=false
        end
    end
    local function unhook()
        release(); input.active=false
        if env.ChliseHubMovementOwner==input then env.ChliseHubMovementOwner=nil end
        if menu and oldIsDown and wrapper then
            pcall(function()
                if rawget(menu,"isDown") == wrapper then
                    rawset(menu,"isDown",oldIsDown)
                end
            end)
        end
        menu=nil;oldIsDown=nil;wrapper=nil
    end
    local function stop()
        toggleRevision+=1
        builderNav=false
        enabled=false
        rotationSeedBusy=false
        rotationSeedReturn=nil
        dropPause=false
        pendingReturn=nil
        returningHome=false
        unhook()
    end
    env.ChliseHubDropRuntime = {
        applyWorld=function(entry)
            stop();currentWorld=refs.worldKey()
            table.clear(points);table.clear(selectedDropIds)
            local drop=entry and entry.drop or {}
            for _,kind in ipairs({"seed","block","block2","breakPoint"}) do
                local p=drop.points and drop.points[kind]
                if type(p)=="table" then
                    local copy=table.clone(p);copy.world=currentWorld
                    local x,y=copy.dropX or copy.x,copy.dropY or copy.y
                    if type(x)=="number" and type(y)=="number" and x>=0 and x<world.w and y>=0 and y<world.h then points[kind]=copy end
                end
            end
            for _,id in ipairs(drop.ids or {}) do selectedDropIds[id]=true end
            threshold=math.clamp(tonumber(drop.threshold) or 200,1,200)
            saveDropSettings()
            return true
        end,
        stop=stop,
        hold=function() release(); unhook() end,
        moving=function() return busy and input.active end,
        enabled=function() return enabled end
    }

    local function pTile()
        local state = _CHLHelpers.getState()
        if not state then return nil end
        return math.floor(state.x),math.floor(state.y-0.475),state
    end
    local pointNames = {seed="Drop Seed",block="Drop Block",block2="Drop Block 2",breakPoint="Posisi Break"}
    local function positionDesc()
        local x,y = pTile()
        return x and ("X: "..x.." | Y: "..y) or "Karakter belum tersedia"
    end
    local function recordPoint(k)
        local x,y,state=pTile()
        if not x then statusUpdate("Gagal: karakter tidak ditemukan");return end
        if k=="seed" or k=="block" or k=="block2" then
            if not state.grounded then
                statusUpdate("Berdiri di lokasi item sebelum menyimpan")
                return
            end
            local face=state.facing<0 and -1 or 1
            points[k]={dropX=x,dropY=y,facing=face,world=refs.worldKey()}
            statusUpdate("Drop "..k.." ITEM ("..x..","..y..
                "), bot berhenti X"..(x-1).." atau X"..(x+1))
        else
            points[k]={x=x,y=y,world=refs.worldKey()}
            statusUpdate("Break ("..x..","..y..") tersimpan")
        end
        saveDropSettings()
    end
    -- v1.0.143 FREEZE FIX (Rotation + Delta): every Auto Drop walked the
    -- WHOLE Lua heap with getgc(true) in one go (no yield). Cache the HUD
    -- and re-scan at most every 30 s, only when the cached one is invalid.
    local hudCache,hudScanAt=nil,0
    local function hudValid(obj)
        local ok,v=pcall(function()
            return type(obj)=="table" and type(rawget(obj,"onDrop"))=="function"
                and type(rawget(obj,"punchRange"))=="function"
                and type(rawget(obj,"handPower"))=="function"
        end)
        return ok and v
    end
    local findHudScan
    local function findHud()
        if hudCache and hudValid(hudCache) then return hudCache end
        if os.clock()<hudScanAt then return nil end
        hudScanAt=os.clock()+30
        hudCache=findHudScan()
        if hudCache then print("[DROP] HUD cached (one-time GC scan)") end
        return hudCache
    end
    findHudScan=function()
        _CHLHelpers.hitchMark("findHudScan")
        local found
        local ok, gc = pcall(getgc,true)
        if not ok or type(gc) ~= "table" then return nil end
        for _, obj in pairs(gc) do
            if type(obj)=="table" then
                local safe,hud=pcall(function()
                    return type(rawget(obj,"onDrop"))=="function"
                        and type(rawget(obj,"punchRange"))=="function"
                        and type(rawget(obj,"handPower"))=="function"
                end)
                if safe and hud then
                    if found then return nil end -- ambiguous: fail closed
                    found=obj
                end
            end
        end
        return found
    end
    -- V68 INTEGRATED NAVIGATION: controller discovered from getgc, as TEST 7/16.
    -- Collision from native ItemDB (doors, gates, VIP), A* + smooth walk + jump/fall/gap.
    local function bindInput()
        if env.ChliseHubMovementOwner and env.ChliseHubMovementOwner~=input then
            return false,env.ChliseHubMove.busyText()
        end
        if menu and wrapper and rawget(menu,"isDown")==wrapper then return true end
        if type(getgc)~="function" then return false,"getgc tidak tersedia" end
        local ok,objects=pcall(getgc,true)
        if not ok or type(objects)~="table" then return false,"getgc gagal" end
        local matches={}
        for _,obj in pairs(objects) do
            if type(obj)=="table" and type(rawget(obj,"isDown"))=="function"
                and type(rawget(obj,"KEYS"))=="table" then
                matches[#matches+1]=obj
            end
        end
        if #matches~=1 then return false,"Controller tidak unik: "..#matches end
        local found=matches[1]
        local orig=rawget(found,"isDown")
        local function intercept(saved,key,...)
            if input.active then
                if key=="keyLeft" then return input.left end
                if key=="keyRight" then return input.right end
                if key=="keyJump" then return input.jump end
                if key=="keyDown" then return input.down end
            end
            return orig(saved,key,...)
        end
        local wrote=pcall(rawset,found,"isDown",intercept)
        if not wrote then return false,"Tidak bisa hook isDown" end
        menu,oldIsDown,wrapper=found,orig,intercept
        env.ChliseHubMove.claim(input,"Auto Drop/Builder",function() pcall(unhook) end)
        input.active=true
        return true
    end

    local function fgItem(x,y)
        if x<0 or x>=world.w or y<0 or y>=world.h then return nil end
        local row=world.fg[y]
        local id=type(row)=="table" and row[x] or 0
        return rawget(db,id or 0)
    end
    local function solidAt(x,y)
        if x<0 or x>=world.w or y>=world.h then return true end
        if y<0 then return false end
        local it=fgItem(x,y)
        if not it then return false end
        if it.combiner then
            local fn=rawget(world,"combinerShut")
            if type(fn)~="function" then return true end
            local ok,shut=pcall(fn,x,y)
            return not ok or shut==true
        end
        if it.vip then
            local fn=rawget(world,"vipMay")
            if type(fn)~="function" then return true end
            local ok,allowed=pcall(fn,x,y)
            return not (ok and allowed)
        end
        if it.entrance or it.gate then
            local switches=rawget(world,"switches")
            local sw=type(switches)=="table" and switches[y*world.w+x]
            if it.gate then return not (sw and sw.off==true) end
            if sw and sw.public then return false end
            local ok,allowed=pcall(function()
                return world.areas.mayBuild(world.lock,x,y)
            end)
            return not (ok and allowed)
        end
        -- Platforms support the feet but are not full-height walls.
        -- Native movement can traverse seeds and one-way platforms.
        if rawget(it,"kind")=="seed" or it.platform==true then return false end
        return it.solid==true
    end
    local function hazardAt(x,y)
        local it=fgItem(x,y)
        return it~=nil and (it.deadly==true or it.hurts==true or it.laser==true)
    end
    local function openAt(x,y)
        return not solidAt(x,y) and not hazardAt(x,y)
    end
    local function supportAt(x,y)
        local it=fgItem(x,y+1)
        return not hazardAt(x,y+1) and (solidAt(x,y+1) or (it and it.platform==true))
    end
    local function standable(x,y)
        -- Match Auto Farm.touchGround: the game allows narrow tree rows
        -- where head-tile data is occupied but the avatar can still walk.
        -- Jump/gap/fall transitions still check their own clearance.
        return openAt(x,y) and supportAt(x,y)
    end
    -- v1.0.30 WORLD MAP: precompute every physically standable cell and
    -- directed walking/jumping/falling transitions. All saved Drop points
    -- share this map; reverse-Dijkstra builds a shortest-route field from
    -- EVERY connected world position to the chosen destination.
    -- v1.0.30: navigation has a separate proto to free local registers
    -- in initializeAutoDropV68. The old navigation implementation is intact.
    local navApi=(function()
    local worldNav=nil
    local navBuilding=false
    local navLastCheck=0

    local function buildWorldNav(force)
        while navBuilding do
            if env.ChliseHubDropGeneration~=generation then return nil,"stopped" end
            task.wait(0.04)
        end
        local now=os.clock()
        -- Cached map only rescans every 4s; forced rebuild is unchanged.
        if not force and worldNav and now-navLastCheck<4 then return worldNav end
        navBuilding=true
        local ok,result=pcall(function()
            local W,H=world.w,world.h
            local openMask,supportMask={},{}
            local changed=not worldNav or worldNav.world~=world
                or worldNav.w~=W or worldNav.h~=H
            for y=0,H-1 do
                for x=0,W-1 do
                    local idx=y*W+x
                    local op=openAt(x,y)
                    local sup=(y+1<H) and supportAt(x,y) or false
                    openMask[idx]=op
                    supportMask[idx]=sup
                    if not changed and (worldNav.openMask[idx]~=op
                        or worldNav.supportMask[idx]~=sup) then
                        changed=true
                    end
                end
                if y%12==11 then task.wait() end
            end
            navLastCheck=os.clock()
            if not changed then return worldNav end

            local nodes,reverse,edges={}, {}, 0
            local count=0
            local function open(x,y)
                return x>=0 and x<W and y>=0 and y<H
                    and openMask[y*W+x]==true
            end
            local function stand(x,y)
                return x>=0 and x<W and y>=0 and y<H-1
                    and openMask[y*W+x]==true
                    and supportMask[y*W+x]==true
            end
            for y=0,H-2 do
                for x=0,W-1 do
                    if stand(x,y) then
                        nodes[y*W+x]=true
                        count+=1
                    end
                end
            end
            local function edge(x,y,nx,ny,kind,cost)
                if not stand(nx,ny) then return end
                local from=y*W+x
                local to=ny*W+nx
                local arr=reverse[to]
                if not arr then arr={};reverse[to]=arr end
                arr[#arr+1]={
                    from=from,to=to,fx=x,fy=y,x=nx,y=ny,
                    kind=kind,cost=cost,
                    key=tostring(from)..">"..tostring(to)..":"..kind
                }
                edges+=1
            end

            -- TEST38 physical arc predicate for Auto Drop world navigation.
            local function longArc(x,y,bx,by)
                if bx<0 or bx>=W or by<0 or by>=H-1 then return false end
                if not stand(bx,by) or not open(bx,by-1) then return false end
                if not open(x,y-1) or not open(x,y-2) then return false end
                local dx,dy=bx-x,by-y
                local dist=math.abs(dx)
                if dist<2 or dist>5 or dy < -2 or dy>3 then return false end
                if dist==5 and dy<0 then return false end
                local takeoff=2 -- sqrt(2 * two-tile rise), with unit gravity
                local landingTime=takeoff+math.sqrt(2*(2+dy))
                for step=1,15 do
                    local t=step/16
                    local elapsed=landingTime*t
                    local tx=math.floor(x+0.5+dx*t)
                    local foot=math.floor(y+1-takeoff*elapsed+0.5*elapsed*elapsed-0.475)
                    if not open(tx,foot) or not open(tx,foot-1) then return false end
                end
                return true
            end
            for y=0,H-2 do
                for x=0,W-1 do
                    if nodes[y*W+x] then
                        -- v1.0.171: straight jump UP through a platform.
                        if open(x,y-1) then
                            for up=1,2 do
                                if not open(x,y-up) then break end
                                if open(x,y-up+1) and stand(x,y-up) and open(x,y-up-1) then
                                    edge(x,y,x,y-up,"jump",2+1.5*up)
                                end
                            end
                        end
                        for _,dir in ipairs({-1,1}) do
                            local nx=x+dir
                            if stand(nx,y) then
                                edge(x,y,nx,y,"walk",1)
                            end
                            -- A tile-wide pit can usually be crossed without
                            -- jumping; let the game physics decide execution.
                            -- Native narrow-corridor walking uses body clearance,
                            -- rather than the head clearance needed for a jump arc.
                            if open(nx,y)
                                and not stand(nx,y)
                                and stand(x+2*dir,y) then
                                edge(x,y,x+2*dir,y,"walkGap",2.2)
                            end
                            -- Valid takeoff clearance + upper landing.
                            -- Every upward edge stays within the native two-tile limit.
                            for rise=1,2 do
                                local ny=y-rise
                                if ny<0 then break end
                                local clear=true
                                for yy=y-1,ny-1,-1 do
                                    if not open(x,yy) then clear=false;break end
                                end
                                if not clear then break end
                                if stand(nx,ny) and open(nx,ny-1) then
                                    edge(x,y,nx,ny,"jump",
                                        2+rise)
                                end
                            end
                            -- Reference TEST38 stair: tight ledge/corridor.
                            -- Do not require clear landing headroom: this is
                            -- precisely why it is separate from jump.
                            for rise=1,2 do
                                local ny=y-rise
                                if ny>=0 and open(x,y-1)
                                    and (rise==1 or open(x,y-2))
                                    and stand(nx,ny)
                                    and not (open(x,ny-1) and open(nx,ny-1))
                                then
                                    edge(x,y,nx,ny,"stair",4+1.6*rise)
                                end
                            end
                            -- Directed falling edges are NOT reversible.
                            if open(nx,y) then
                                for drop=1,40 do
                                    local ny=y+drop
                                    if ny>=H-1 then break end
                                    if not open(nx,ny) or not open(nx,ny-1) then
                                        break
                                    end
                                    if stand(nx,ny) then
                                        edge(x,y,nx,ny,"fall",1+drop)
                                        break
                                    end
                                end
                            end
                            -- Jump across multiple missing floor tiles.
                            if open(x,y-1) and open(x,y-2) then
                                for dist=2,4 do
                                    local clear=true
                                    for j=1,dist-1 do
                                        local cx=x+j*dir
                                        if not open(cx,y) or not open(cx,y-1)
                                            or not open(cx,y-2) then
                                            clear=false;break
                                        end
                                    end
                                    local landing=x+dist*dir
                                    if clear and stand(landing,y)
                                        and open(landing,y-2) then
                                        edge(x,y,landing,y,"gap",dist+1.5)
                                    end
                                end
                            end

                            for dist=2,5 do
                                local bx=x+dir*dist
                                for dy=-2,3 do
                                    local by=y+dy
                                    if longArc(x,y,bx,by) then
                                        edge(x,y,bx,by,"longjump",
                                            3+dist*0.65+math.abs(dy)*0.65)
                                    end
                                end
                            end
                        end
                    end
                end
                if y%10==9 then task.wait() end
            end
            local nextMap={
                world=world,w=W,h=H,openMask=openMask,
                supportMask=supportMask,nodes=nodes,reverse=reverse,
                routes={},blocked={},nodeCount=count,edgeCount=edges
            }
            print("[V68 WORLD MAP] BUILT",W,"x",H,
                "| standable",count,"| directed edges",edges)
            return nextMap
        end)
        navBuilding=false
        if not ok then
            warn("[V68 WORLD MAP] build error:",result)
            return nil,tostring(result)
        end
        worldNav=result
        return worldNav
    end

    local function routeField(gx,gy)
        local nav,err=buildWorldNav(false)
        if not nav then return nil,err end
        local W=nav.w
        if gx<0 or gx>=nav.w or gy<0 or gy>=nav.h then
            return nil,"Drop point outside world"
        end
        local target=gy*W+gx
        if not nav.nodes[target] then
            return nil,("Drop point (%d,%d) has no safe standing floor")
                :format(gx,gy)
        end
        local time=os.clock()
        local expired=false
        for k,t in pairs(nav.blocked) do
            if t<=time then nav.blocked[k]=nil;expired=true end
        end
        if expired then nav.routes={} end
        if nav.routes[target] then return nav.routes[target] end

        local heap,nHeap={},0
        local function push(id,d)
            nHeap+=1
            local i=nHeap
            while i>1 do
                local p=math.floor(i/2)
                if heap[p].d<=d then break end
                heap[i]=heap[p];i=p
            end
            heap[i]={id=id,d=d}
        end
        local function pop()
            if nHeap==0 then return nil end
            local top=heap[1]
            local last=heap[nHeap]
            heap[nHeap]=nil
            nHeap-=1
            if nHeap>0 then
                local i=1
                while i*2<=nHeap do
                    local c=i*2
                    if c<nHeap and heap[c+1].d<heap[c].d then c+=1 end
                    if heap[c].d>=last.d then break end
                    heap[i]=heap[c];i=c
                end
                heap[i]=last
            end
            return top
        end
        local dist={[target]=0}
        local nextHop={}
        local reachable=0
        push(target,0)
        while nHeap>0 do
            local top=pop()
            if top.d~=dist[top.id] then continue end
            reachable+=1
            for _,e in ipairs(nav.reverse[top.id] or {}) do
                local expiry=nav.blocked[e.key]
                if not expiry or expiry<=time then
                    local newCost=top.d+e.cost
                    if newCost<(dist[e.from] or math.huge) then
                        dist[e.from]=newCost
                        nextHop[e.from]=e
                        push(e.from,newCost)
                    end
                end
            end
            if reachable%500==0 then task.wait() end
        end
        local result={target=target,distance=dist,nextHop=nextHop,
            reachable=reachable}
        nav.routes[target]=result
        print("[V68 WORLD MAP] DESTINATION",gx,gy,
            "| reachable",reachable,"/",nav.nodeCount)
        return result
    end

    local function findPath(sx,sy,gx,gy)
        local nav,err=buildWorldNav(false)
        if not nav then return nil,err end
        local field,why=routeField(gx,gy)
        if not field then return nil,why end
        if sx<0 or sx>=nav.w or sy<0 or sy>=nav.h then
            return nil,"Avatar outside world grid"
        end
        local start=sy*nav.w+sx
        if not nav.nodes[start] then
            return nil,("Avatar (%d,%d) not on safe mapped floor"):format(sx,sy)
        end
        if start==field.target then return {} end
        if not field.nextHop[start] then
            print("[V68 WORLD MAP] UNREACHABLE",sx,sy,"->",gx,gy,
                "| destination reachable",field.reachable,
                "| total nodes",nav.nodeCount)
            return nil,("No physically mapped route (%d,%d)->(%d,%d)")
                :format(sx,sy,gx,gy)
        end
        local path,cur={},start
        for _=1,nav.w*nav.h do
            if cur==field.target then break end
            local e=field.nextHop[cur]
            if not e then return nil,"Mapped route interrupted" end
            path[#path+1]=e
            cur=e.to
        end
        if cur~=field.target then return nil,"Mapped route loop" end
        print("[V68 WORLD ROUTE]",sx,sy,"->",gx,gy,
            "| steps",#path,"| weight",math.floor(field.distance[start]*10)/10)
        return path
    end
    local function steer(state,target,tolerance)
        local dx=target-state.x
        local vx=state.vx or 0
        local decel=state.grounded and 48 or 17
        local dir=0
        if math.abs(dx)>(tolerance or 0.12) then
            dir=dx>0 and 1 or -1
            if vx*dir>0 and vx*vx/(2*decel)>=math.abs(dx)-(tolerance or 0.12)*0.5 then
                dir=0
            end
        end
        input.left=dir<0
        input.right=dir>0
    end
    local function walkSegment(tx,ty,liveFloor)
        local target=tx+0.5
        local started=os.clock()
        local startX=pTile()
        local maxSec=4+math.abs(target-(startX or target))*0.8
        local previousX,lastMove=nil,started
        while alive() and busy and os.clock()-started<maxSec do
            local _,currentY,s=pTile()
            if not s or s.dead or math.abs(currentY-ty)>1 then release();return false end
            if liveFloor then
                if currentY~=ty then release();return false end
                local column=math.floor(s.x)
                local direction=target>s.x and 1 or -1
                local nextColumn=math.abs(target-s.x)<0.5 and tx or column+direction
                if not standable(column,ty) or not standable(nextColumn,ty) then
                    release();return false
                end
            end
            steer(s,target,0.12)
            if math.abs(s.x-target)<0.26 and math.abs(s.vx or 0)<2.5 then
                release();return true
            end
            if previousX==nil or math.abs(previousX-s.x)>0.07 then
                previousX=s.x;lastMove=os.clock()
            end
            if os.clock()-lastMove>2 then break end
            task.wait(0.04)
        end
        release();return false
    end
    local function jumpStep(e)
        if e.fy-e.y>2 then return false end
        if not walkSegment(e.fx,e.fy) then return false end
        release();task.wait(0.08)
        local t0=os.clock()
        local airborne=false
        local target=e.x+0.5
        local top=e.y+1
        local steeringStarted=false
        input.jump=true
        while alive() and busy and os.clock()-t0<3.1 do
            local _,_,s=pTile()
            if not s or s.dead then break end
            if s.grounded==false then airborne=true end
            if airborne and (s.y<=top+0.02 or (s.vy or 0)>=0) then
                input.jump=false
            end
            -- Delay lateral steering until the avatar is above the
            -- platform's collision face. A taller ledge needs a small
            -- extra horizontal lead to reach its landing before descent.
            local approach=0.25
            if s.y<=top+approach then steeringStarted=true end
            if steeringStarted then
                steer(s,target,0.12)
            else
                steer(s,e.fx+0.5,0.15)
            end
            if airborne and s.grounded then
                local sy=math.floor(s.y-0.475)
                if sy==e.y and math.abs(s.x-target)<0.35 then
                    release()
                    return true
                end
                print("[V68 LEDGE] landed",math.floor(s.x),sy,
                    "| expected",e.x,e.y,"| climb",climb)
                break
            end
            task.wait(0.04)
        end
        release()
        return false
    end
    local function fallStep(e)
        local t0=os.clock()
        local airborne=false
        release()
        while alive() and busy and os.clock()-t0<3.5 do
            local _,currentY,s=pTile()
            if not s then break end
            steer(s,e.x+0.5,0.12)
            if s.grounded==false then airborne=true end
            if currentY==e.y and s.grounded then
                release()
                return walkSegment(e.x,e.y)
            end
            if airborne and s.grounded and currentY~=e.y then break end
            if currentY>e.y+1 then break end
            task.wait(0.04)
        end
        release();return false
    end
    local function gapStep(e)
        if not walkSegment(e.fx,e.fy) then return false end
        release();task.wait(0.08)
        local dir=e.x>e.fx and 1 or -1
        local takeoff=e.fx+0.5+dir*0.55
        local t0=os.clock()
        local jumped,airborne=false,false
        while alive() and busy and os.clock()-t0<3 do
            local _,_,s=pTile()
            if not s then break end
            if not jumped then
                steer(s,takeoff,0.03)
                if (s.x-takeoff)*dir>=0 then jumped=true;input.jump=true end
            else
                if s.grounded==false then airborne=true end
                if airborne and (s.vy or 0)>=0 then input.jump=false end
                steer(s,e.x+0.5,0.12)
                if airborne and s.grounded then
                    local y=math.floor(s.y-0.475)
                    local ok=y==e.y and math.abs(s.x-(e.x+0.5))<0.35
                    release();return ok
                end
            end
            task.wait(0.04)
        end
        release();return false
    end
    local function walkGapStep(e)
        -- Keep continuous horizontal input over a one-tile hole.
        -- Abort if the avatar falls below the intended landing level.
        local direction=e.x>e.fx and 1 or -1
        local started=os.clock()
        while alive() and busy and os.clock()-started<3 do
            local _,y,s=pTile()
            if not s or y>e.y+1 then break end
            input.left=direction<0
            input.right=direction>0
            input.jump=false
            if math.floor(s.x)==e.x and y==e.y and s.grounded then
                release()
                return true
            end
            task.wait(0.04)
        end
        release()
        return false
    end

    local function longJumpStep(e)
        if not walkSegment(e.fx,e.fy) then return false end
        release();task.wait(0.045)
        local _,_,origin=pTile()
        if not origin or not origin.grounded then return false end
        local startY=origin.y
        local dir=e.x>e.fx and 1 or -1
        local target=e.x+0.5
        local airborne=false
        input.jump=true
        local t0=os.clock()
        while alive() and busy and os.clock()-t0<2.6 do
            local x,y,s=pTile()
            if not s or s.dead then break end
            if not s.grounded then airborne=true end
            local clearance=e.y<=e.fy-2 and 1.10 or 0.72
            if airborne and startY-s.y>=clearance then
                local vx=s.vx or 0
                local dx=target-s.x
                local predicted=dx-vx*math.abs(vx)/95
                if math.abs(dx)<0.12 and math.abs(vx)<0.8 then
                    input.left=false;input.right=false
                elseif math.abs(vx)>1 and predicted*vx<0 then
                    input.left=vx>0;input.right=vx<0
                else
                    input.left=dir<0;input.right=dir>0
                end
            else
                input.left=false;input.right=false
            end
            if airborne and (s.vy or 0)>=0 then input.jump=false end
            if airborne and s.grounded then
                release()
                if x==e.x and y==e.y then return true end
                print("[V68 NAV] longjump landed",x,y,
                    "expected",e.x,e.y,"repath")
                return false
            end
            task.wait(0.025)
        end
        release()
        return false
    end

    local function stairStep(e)
        -- TEST38 reference stair/hug-wall movement; reuse existing
        -- Auto Drop native input owner rather than hooking a second time.
        local direction=e.x>e.fx and 1 or -1
        local hug=e.fx+0.5+direction*0.17
        for attempt=1,3 do
            if not alive() or not busy then return false end
            local sx,sy,state=pTile()
            if not state or state.dead then return false end
            if sx==e.x and sy==e.y and state.grounded then
                return walkSegment(e.x,e.y)
            end
            if sx~=e.fx or sy~=e.fy or not state.grounded then
                return false
            end
            local approach=os.clock()
            while alive() and busy and os.clock()-approach<1.05 do
                local _,_,s=pTile()
                if not s or s.dead or not s.grounded then break end
                steer(s,hug,0.035)
                if math.abs(s.x-hug)<0.07
                    and math.abs(s.vx or 0)<1.6 then break end
                task.wait(0.025)
            end
            release()
            task.wait(0.07)
            if not alive() or not busy then return false end
            input.jump=true
            local t0=os.clock()
            local airborne=false
            local landedX,landedY=nil,nil
            while alive() and busy and os.clock()-t0<2.15 do
                local x,y,s=pTile()
                if not s or s.dead then break end
                if not s.grounded then airborne=true end
                if airborne and (s.y<=e.y+0.92
                    or (s.vy or 0)>=0) then input.jump=false end
                local forward=airborne and
                    ((attempt==1 and s.y<=e.y+1.03)
                    or (attempt==2 and s.y<=e.fy+0.70)
                    or (attempt==3 and s.y<=e.fy+0.52))
                if forward then
                    input.left=direction<0
                    input.right=direction>0
                else
                    steer(s,hug,0.06)
                end
                if airborne and s.grounded then
                    landedX,landedY=x,y
                    break
                end
                if not airborne and os.clock()-t0>0.50 then break end
                task.wait(0.025)
            end
            release()
            if landedY==e.y then
                if landedX==e.x then return true end
                return walkSegment(e.x,e.y)
            end
            if not landedX or landedX~=e.fx or landedY~=e.fy then
                print("[V68 STAIR] landed elsewhere",
                    landedX,landedY,"expected",e.x,e.y)
                return false
            end
        end
        release()
        return false
    end
    local function executePath(path)
        local i=1
        while i<=#path and alive() and busy do
            local e=path[i]
            local ok=false
            if e.kind=="walk" then
                local last=i
                local dir=e.x-e.fx
                while path[last+1] and path[last+1].kind=="walk"
                    and path[last+1].x-path[last+1].fx==dir
                    and path[last+1].y==e.y do
                    last+=1
                end
                local final=path[last]
                print("[V68 WALK]",e.fx,"->",final.x,"Y",final.y)
                ok=walkSegment(final.x,final.y)
                i=last
            elseif e.kind=="walkGap" then
                print("[V68 WALK GAP]",e.fx,e.fy,"->",e.x,e.y)
                ok=walkGapStep(e)
            elseif e.kind=="jump" then
                print("[V68 JUMP]",e.fx,e.fy,"->",e.x,e.y,
                    "| rise",e.fy-e.y)
                ok=jumpStep(e)
            elseif e.kind=="fall" then
                print("[V68 FALL]",e.fx,e.fy,"->",e.x,e.y)
                ok=fallStep(e)
            elseif e.kind=="gap" then
                print("[V68 GAP]",e.fx,e.fy,"->",e.x,e.y)
                ok=gapStep(e)
            elseif e.kind=="longjump" then
                print("[V68 LONGJUMP]",e.fx,e.fy,"->",e.x,e.y)
                ok=longJumpStep(e)
            elseif e.kind=="stair" then
                print("[V68 STAIR]",e.fx,e.fy,"->",e.x,e.y)
                ok=stairStep(e)
            end
            if not ok then
                release()
                return false,path[i]
            end
            i+=1
        end
        release()
        return alive() and busy
    end
    -- If a fall/jump leaves the avatar physically off the A* floor map,
    -- wait for landing or walk to an adjacent real mapped floor.
    -- Never teleport or pretend the unmapped tile is traversable.
    local function recoverMappedStart()
        local nav,reason=buildWorldNav(true)
        if not nav then return false,reason end
        local untilAt=os.clock()+4.2
        while alive() and busy and os.clock()<untilAt do
            local x,y,body=pTile()
            if not x or not body or body.dead then
                release()
                return false,"Recovery: avatar unavailable"
            end
            if body.grounded and nav.nodes[y*nav.w+x] then
                release()
                print("[V68 RETURN RECOVERY] Landed on mapped tile",x,y)
                return true
            end
            if body.grounded then
                local target
                for radius=1,2 do
                    for _,dir in ipairs({-1,1}) do
                        local nx=x+radius*dir
                        if nx>=0 and nx<nav.w and nav.nodes[y*nav.w+nx] then
                            local clear=true
                            for step=1,radius do
                                if not openAt(x+dir*step,y) then clear=false;break end
                            end
                            if clear then target=nx+0.5;break end
                        end
                    end
                    if target then break end
                end
                if not target then
                    release()
                    return false,("Recovery: no adjacent mapped floor at (%d,%d)")
                        :format(x,y)
                end
                steer(body,target,0.1)
                task.wait(0.04)
            else
                release()
                task.wait(0.07)
            end
        end
        release()
        return false,"Recovery: landing timeout"
    end
    local function walkTo(tx,ty,fresh)
        local started=os.clock()
        local attempts=0
        local refreshed=false
        while alive() and busy and os.clock()-started<90 do
            local x,y=pTile()
            if not x then return false,"State karakter tidak tersedia" end
            if x==tx and y==ty then release();return true end
            -- Roof placement changes the map, but a level corridor can be
            -- verified directly from live tiles without rebuilding all edges.
            if y==ty then
                local clear=true
                local direction=tx>=x and 1 or -1
                for cx=x,tx,direction do
                    if not standable(cx,ty) then clear=false;break end
                end
                if clear then
                    if walkSegment(tx,ty,true) then return true end
                    if not alive() or not busy then return false,"Perjalanan dibatalkan" end
                    x,y=pTile()
                    if not x then return false,"State karakter tidak tersedia" end
                    fresh=true
                end
            end
            if fresh and not refreshed then
                local nav,err=buildWorldNav(true)
                if not nav then return false,err end
                refreshed=true
            end
            local path,why=findPath(x,y,tx,ty)
            if not path and not refreshed then
                local nav,err=buildWorldNav(true)
                if not nav then return false,err end
                refreshed=true
                path,why=findPath(x,y,tx,ty)
            end
            if not path and type(why)=="string"
                and why:find("not on safe mapped floor",1,true) then
                print("[V68 RETURN RECOVERY] Recovering actual position",x,y)
                local recovered,err=recoverMappedStart()
                if recovered then
                    release()
                    task.wait(0.08)
                    continue
                end
                return false,err or why
            end
            if not path then return false,why end
            print("[V68 PATH]",x,y,"->",tx,ty,"steps",#path)
            local ok,failed=executePath(path)
            if not busy then return false,"Perjalanan dibatalkan" end
            local xx,yy=pTile()
            if ok and xx==tx and yy==ty then release();return true end
            attempts+=1
            if not ok and failed and worldNav then
                -- Avoid repeating an impossible jump or blocked corridor.
                worldNav.blocked[failed.key]=os.clock()+20
                worldNav.routes={}
                print("[V68 WORLD ROUTE] blocked",failed.kind,
                    failed.fx,failed.fy,"->",failed.x,failed.y,
                    "| alternate route requested")
            end
            buildWorldNav(true)
            if attempts>=12 then return false,"Mapped movement failed 12 times" end
            release();task.wait(0.3)
        end
        release()
        return false,"Perjalanan dibatalkan/timeout"
    end
        return {
            walkTo=walkTo,
            buildWorldNav=buildWorldNav,
            routeField=routeField,
        }
    end)()

    -- Share the existing map-aware Auto Drop movement with World Builder.
    -- Exclusive owner: no second key interception or competing pathfinder.
    env.ChliseHubWorldBuilderNav={
        walk=function(x,y,fresh,onStep,routeOptions)
            if env.ChliseHubReturnMoving and env.ChliseHubMovementOwner then
                -- Everything is paused by CH RETURN: free whoever still holds
                -- the movement (Farm touch OR Drop/Builder input).
                env.ChliseHubMove.forceRelease("CH RETURN")
            end
            if builderNav or busy or (enabled and not env.ChliseHubReturnMoving) or dropPause
                or (guardPaused and not env.ChliseHubReturnMoving)
                or env.ChliseHubMovementOwner then
                return false,(env.ChliseHubMovementOwner and env.ChliseHubMove.busyText()) or "movement busy (Auto Drop/Builder sibuk)"
            end
            local farm=env.ChliseHubFarmRuntime
            if not farm or type(farm.navigate)~="function" then return false,"Navigator rotasi belum tersedia" end
            builderNav=true
            busy=true
            -- DF uses the Rotation route planner and movement controller.
            local worker,watchdog,workerSince,workerError
            local workerDone=false
            local stepping=type(onStep)=="function"
            if stepping then
                worker=task.spawn(function()
                    while stepping and builderNav do
                        workerSince=os.clock()
                        local ok,done=pcall(onStep)
                        workerSince=nil
                        if not ok or done==false then
                            workerError=ok and "build pending" or tostring(done)
                            release()
                            builderNav=false
                            busy=false
                            break
                        end
                        task.wait(0.04)
                    end
                    workerDone=true
                end)
            end
            if worker then
                watchdog=task.spawn(function()
                    while stepping and builderNav do
                        if workerSince and os.clock()-workerSince>=3 then
                            workerError="Pemasangan timeout; posisi terakhir dipertahankan"
                            stepping=false;builderNav=false;busy=false
                            release()
                            pcall(task.cancel,worker)
                            workerDone=true
                            break
                        end
                        task.wait(0.1)
                    end
                end)
            end
            local ok,done,reason=pcall(farm.navigate,x,y,function()
                return builderNav and busy and env.ChliseHubDropGeneration==generation
            end,stepping,routeOptions)
            stepping=false
            release()
            if watchdog then pcall(task.cancel,watchdog) end
            if worker then
                local deadline=os.clock()+2
                while not workerDone and os.clock()<deadline do task.wait(0.02) end
                if not workerDone then
                    pcall(task.cancel,worker)
                    workerError="Pemasangan belum selesai; posisi terakhir dipertahankan"
                end
            end
            release();unhook()
            if workerError then done=false;reason=workerError end
            busy=false;builderNav=false
            if not ok then return false,tostring(done) end
            return done,reason
        end,
        cancel=function() builderNav=false;busy=false;release() end,
        busy=function() return builderNav end
    }

    local function inventoryCounts()
        local active=_CHLHelpers.getGameInventory()
        if not active or type(active.slots)~="table" then return nil end
        local counts={}
        for k,slot in pairs(active.slots) do
            if type(slot)=="table" then
                local id=tonumber(slot.id or slot.itemId or slot.itemID)
                local n=tonumber(slot.n or slot.count or slot.amount or slot.qty)
                if id and n and n>0 then counts[id]=(counts[id] or 0)+n end
            elseif type(slot)=="number" and tonumber(k) and slot>0 then
                local id=tonumber(k)
                counts[id]=(counts[id] or 0)+slot
            end
        end
        return counts
    end
    local function category(id)
        local item=rawget(db,id)
        if type(item)~="table" then return nil end
        local kind=rawget(item,"kind")
        if kind=="seed" then return "seed" end
        if kind=="tool" or kind=="cloth" or kind=="clothes"
            or kind=="consumable" or rawget(item,"lock")
            or rawget(item,"area") or rawget(item,"vend")
            or rawget(item,"display") then return nil end
        return "block"
    end
    local dropRetryAfter = {} -- per-item cooldown prevents repeated rejected/returned drops
    local function findPending()
        local counts=inventoryCounts() or {}
        local pending={}
        local now=os.clock()
        local watch=now-lastDropWatch>=10
        -- Read APPROVED item IDs directly, including their native count().
        -- An item at 200 must not be missed because a slots enumeration was
        -- stale or the item was absent from the latest dropdown refresh.
        for id in pairs(selectedDropIds) do
            local kind=category(id)
            local bySlots=counts[id] or 0
            local byNative=_CHLHelpers.countItem(id)
            local n=tonumber(byNative) or 0
            if n<=0 then n=bySlots
            elseif bySlots>0 then n=math.min(n,bySlots) end
            if watch then
                print("[AUTO DROP WATCH]",kind or "unsupported","ID",id,
                    "| slots",bySlots,"native",byNative,
                    "| threshold",threshold,
                    "| retry sec",math.max(0,math.ceil(
                        (dropRetryAfter[id] or 0)-now)))
            end
            if kind and n>=threshold and os.clock()>=(dropRetryAfter[id] or 0)
                and not (rotation.enabled and id==rotation.selectedBlock) then
                pending[#pending+1]={id=id,n=n,kind=kind}
            end
        end
        if watch then lastDropWatch=now end
        table.sort(pending,function(a,b) return a.id<b.id end)
        return pending
    end
    local function anySelectedFull()
        local counts=inventoryCounts()
        if type(counts)~="table" then return nil end
        for id in pairs(selectedDropIds) do
            if category(id) and not (rotation.enabled and id==rotation.selectedBlock) then
                local native=_CHLHelpers.countItem(id)
                local n=tonumber(native) or 0
                if n<=0 then n=counts[id] or 0
                elseif (counts[id] or 0)>0 then
                    n=math.min(n,counts[id])
                end
                if n>=threshold then return true end
            end
        end
        return false
    end
    local function dropOne(hud,it)
        local fn=rawget(hud,"onDrop")
        local before=_CHLHelpers.countItem(it.id)
        if before<=0 then return true end
        -- The threshold is a trigger, not a reserve quantity. When the
        -- selected item has 200 in inventory, send all 200 to native onDrop.
        -- Do not silently reserve 50 seeds: that caused 200 -> 150 drops.
        -- it.amount (Rotation low-soil drop) sends only the excess.
        local amount=math.min(before,it.amount or 200)
        if amount<=0 then return true end
        print("[AUTO DROP REQUEST]",it.kind,"ID",it.id,
            "| stock",before,"| requested",amount,"| threshold",threshold)
        local ok,err=pcall(fn,it.id,amount)
        if not ok then return false,"onDrop error: "..tostring(err) end
        -- Inventory updates may arrive well AFTER the native onDrop call.
        -- Wait for reconciliation instead of treating a delayed server ACK
        -- as a failed drop, which previously left Farm paused at 180/200.
        local after=_CHLHelpers.countItem(it.id)
        local deadline=os.clock()+4
        while alive() and after>=before and os.clock()<deadline do
            task.wait(0.15)
            after=_CHLHelpers.countItem(it.id)
        end
        if not alive() then
            return false,"Drop was interrupted by Auto Drop OFF"
        end
        if after>=before then
            -- The server did not confirm this drop. Retry later, but do
            -- not report success or issue duplicate drops on this trip.
            dropRetryAfter[it.id]=os.clock()+10
            statusUpdate("Drop ID "..it.id.." belum terkonfirmasi | Farm PAUSE")
            return false,"Drop not confirmed for ID "..it.id,"unconfirmed"
        end
        -- Even if inventory decreased, give the server time to reconcile.
        -- Never endlessly retry on the same trip.
        local dropped=math.max(0,before-after)
        dropRetryAfter[it.id]=os.clock()+10
        statusUpdate("Drop ID "..it.id..": "..before.." -> "..after..
            " | actual "..dropped.."/"..amount)
        if dropped<amount then
            -- A partial response must never be described as 200 dropped.
            -- Do not resend immediately: the server may still reconcile.
            warn("[AUTO DROP PARTIAL] ID",it.id,
                "| requested",amount,"| confirmed",dropped,
                "| remaining",after,"| retry on next eligible trip")
        end
        return true
    end
    -- Target = ITEM tile; character stands one cell to either side.
    local function walkToDropTarget(point)
        local tx,ty=point.dropX,point.dropY
        if type(tx)~="number" or type(ty)~="number" then
            return nil,"Re-save Drop item tile"
        end
        -- Stand on the side the bot is approaching FROM, facing the drop
        -- tile, so it never walks across (and re-takes) the pile:
        -- coming from the right -> stand at tx+1 facing left (-1);
        -- coming from the left  -> stand at tx-1 facing right (+1).
        -- Same column: fall back to the facing saved with the point.
        local px=pTile()
        local preferred
        if px and px>tx then preferred=-1
        elseif px and px<tx then preferred=1
        else preferred=point.facing==-1 and -1 or 1 end
        print("[DROP STAND] target",tx,ty,"| from X",px or "-",
            "| stand X",tx-preferred,"facing",preferred<0 and "LEFT" or "RIGHT")
        local lastError="No adjacent route"
        for _,face in ipairs({preferred,-preferred}) do
            local standX=tx-face
            if standX>=0 and standX<world.w then
                local ok,reason=navApi.walkTo(standX,ty)
                if ok then
                    return {x=standX,y=ty,facing=face,
                        dropX=tx,dropY=ty}
                end
                lastError=reason or lastError
            end
        end
        return nil,lastError
    end
    -- A drop tile must be free: items dropped toward a solid tile spill
    -- onto the player's own tile and are picked up again on the next pass.
    env.ChliseHubDropRuntime.targetProblem=function(point)
        local x,y=point and point.dropX,point and point.dropY
        if type(x)~="number" or type(y)~="number" then return "Re-save Drop item tile" end
        if x<0 or y<0 or x>=world.w or y>=world.h then return "Posisi Drop di luar world" end
        -- Only a SOLID / harmful foreground blocks a drop. A planted seed or
        -- tree, door, sign etc. on the tile does not stop items landing.
        local row=type(world.fg)=="table" and world.fg[y]
        local fg=type(row)=="table" and row[x] or nil
        local item=type(fg)=="number" and fg~=0 and db[fg] or nil
        if type(item)=="table" and (item.solid or item.deadly
            or item.hurts or item.laser) then
            return "Tile Posisi Drop ("..x..","..y..") tertutup "..
                tostring(item.name or ("ID "..fg)).." (solid); pindahkan ke tile kosong"
        end
        return nil
    end
    -- Where did the stack actually land? Largest stack of `itemId`
    -- within 2 tiles of the target. Returns tileX, tileY, count.
    env.ChliseHubDropRuntime.findLanding=function(itemId,point)
        local fn=rawget(world,"dropList")
        if type(fn)~="function" then return nil end
        local ok,list=pcall(fn)
        if not ok or type(list)~="table" then return nil end
        local bx,by,bn
        for _,d in pairs(list) do
        if _CHLHelpers.isHiddenCollectDrop(d) then continue end
            if type(d)=="table" and d.id==itemId and type(d.x)=="number"
                and type(d.y)=="number" and (tonumber(d.n) or 0)>0
                and math.abs(math.floor(d.x)-point.dropX)<=2
                and math.abs(math.floor(d.y)-point.dropY)<=2
                and (not bn or d.n>bn) then
                bx,by,bn=math.floor(d.x),math.floor(d.y),d.n
            end
        end
        return bx,by,bn
    end
    local function faceDropTarget(stand)
        for _=1,8 do
            if not alive() or not busy then return false,"cancelled" end
            local x,y,state=pTile()
            if not state or x~=stand.x or y~=stand.y
                or not state.grounded then return false,"stand tile changed" end
            if type(state.facing)=="number" and state.facing*stand.facing>0 then
                release()
                return true
            end
            input.left=stand.facing<0
            input.right=stand.facing>0
            task.wait(0.03)
            release()
            task.wait(0.035)
        end
        return false,"facing could not be confirmed"
    end
    local blockFallback=(function()
return function(points,world,id,amount,a)
    local before=a.count(id)
    local target=before-math.min(before,amount or 200)
    local first=points.block
    local why="Simpan Posisi Drop Block terlebih dahulu"
    for index,key in ipairs({"block","block2"}) do
        if not a.live() then return false,"Dihentikan / world berubah" end
        local point=points[key]
        if type(point)~="table" or point.world~=world
            or type(point.dropX)~="number" or type(point.dropY)~="number" then continue end
        if index==2 and first and point.dropX==first.dropX and point.dropY==first.dropY then continue end
        local stock=a.count(id)
        if stock<=target then return true end
        if stock>before then return false,"Isi tas bertambah; periksa muatan sebelum mengulang drop" end
        if index==2 then a.status("Drop Block 1 belum menerima seluruh muatan; pindah ke Drop Block 2") end
        local done,reason,code=a.attempt(point,stock-target)
        why=reason or "Drop belum terkonfirmasi"
        if not a.live() then return false,"Dihentikan / world berubah" end
        if a.count(id)<=target then return true end
        -- Only a rejected/partial drop may switch points; never replay an RPC error.
        if not done and code~="unconfirmed" and code~="target" then return false,why end
    end
    return false,"Drop Block belum selesai; periksa kedua titik | "..tostring(why)
end

    end)()
    local function dropAtPoint(hud,it,point,beforeDrop)
        local problem=env.ChliseHubDropRuntime.targetProblem(point)
        if problem then return false,problem,"target" end
        local stand,why=walkToDropTarget(point)
        if not stand then return false,why end
        local faced,reason=faceDropTarget(stand)
        if not faced then return false,reason end
        release()
        if not alive() or point.world~=refs.worldKey() then return false,"Dihentikan / world berubah" end
        if beforeDrop then
            local ready,err=beforeDrop()
            if ready~=true then return false,err or "Drop dibatalkan sebelum dikirim" end
        end
        local done,err,code=dropOne(hud,it)
        if not done then return false,err,code end
        if it.kind=="block" then env.ChliseHubDropRuntime.lastBlockPoint=point end
        task.wait(.2)
        local lx,ly=env.ChliseHubDropRuntime.findLanding(it.id,point)
        local reserved=env.ChliseHubReservedDropTiles
        if lx and type(reserved)=="table" then reserved[lx..","..ly]=true end
        env.ChliseHubNoCollectUntil=os.clock()+(tonumber(env.ChliseHubDropNoCollectSec) or 2)
        return true
    end
    local function dropWithBackup(hud,it,point,beforeDrop,external)
        if it.kind~="block" or external then return dropAtPoint(hud,it,point,beforeDrop) end
        local tripWorld=refs.worldKey()
        return blockFallback(points,tripWorld,it.id,it.amount,{
            count=_CHLHelpers.countItem,
            live=function()return alive() and refs.worldKey()==tripWorld end,
            status=statusUpdate,
            attempt=function(p,n)
                return dropAtPoint(hud,{kind="block",id=it.id,amount=n},p,beforeDrop)
            end,
        })
    end
    local function runTrip(items,returnPoint)
        local back=returnPoint or points.breakPoint
        if not back then return false,"Simpan posisi Break atau aktifkan Auto Farm" end
        if not returningHome then
            for _,it in ipairs(items) do
                if not points[it.kind] then return false,"Simpan posisi Drop "..it.kind end
            end
        end
        if type(back)=="table" and back.world and back.world~=refs.worldKey() then
            return false,"World berubah"
        end
        local enough=false
        for _,it in ipairs(items) do
            if _CHLHelpers.countItem(it.id)>=threshold then enough=true;break end
        end
        if not enough and not returningHome then
            print("[DROP] WAIT, no item meets threshold")
            return true
        end
        -- A retry after confirmed drops is return-only: no HUD scan,
        -- no remote drop and no item travelling.
        local hud=nil
        if not returningHome then
            hud=findHud()
            if not hud then return false,"HUD.onDrop belum ditemukan/ambigu" end
        end
        local ok,why=bindInput()
        if not ok then return false,why end
        for _,it in ipairs(items) do
            if not alive() then return false,"Dibatalkan" end
            local point=points[it.kind]
            if not point or point.world~=refs.worldKey() then return false,"Posisi drop tidak valid" end
            if returningHome or _CHLHelpers.countItem(it.id)<threshold then
                print("[DROP] Skip travel: below threshold / return-only",it.id)
                continue
            end
            if it.kind=="block" then
                local done,reason=dropWithBackup(hud,it,point)
                if not done then return false,reason end
            else
            local stand,reason=walkToDropTarget(point)
            if not stand then return false,reason end
            local faced,why=faceDropTarget(stand)
            if not faced then return false,why end
            release()
            if _CHLHelpers.countItem(it.id)<threshold then
                print("[DROP] Skip drop: threshold no longer met",it.id)
                continue
            end
            print("[DROP TARGET] ITEM",point.dropX,point.dropY,
                "STAND",stand.x,stand.y,"FACING",stand.facing)
            local done,reason=dropOne(hud,it)
            if not done then return false,reason end
            end
        end
        returningHome=true
        statusUpdate(returnPoint and "Kembali ke posisi Auto Farm" or "Kembali ke posisi Break")
        local arrived,reason=navApi.walkTo(back.x,back.y)
        if not arrived then return false,reason end
        -- Drops remaining in the world or inventory must NOT hold PNB.
        return true
    end

    -- Dedicated Rotation Seed Trip, independent of manual Auto Drop ON.
    -- Uses the same approved native HUD.onDrop and A* navigator.
    -- Return-only retries do not re-drop already confirmed seed.
    env.ChliseHubDropRuntime.rotationSeedReturning=function(itemId)
        return rotationSeedReturn~=nil
            and rotationSeedReturn.seed==itemId
    end
    env.ChliseHubDropRuntime.rotationSeedTrip=function(itemId,home,keep)
        -- `keep` seeds stay in the inventory for the remaining planting
        -- spots; only the excess is dropped. nil keeps the old behavior
        -- (drop a full 200 stack).
        local keepN=keep~=nil and math.max(0,math.floor(tonumber(keep) or 0)) or nil
        if not rotation.enabled or not rotation.selectedSeed
            or itemId~=rotation.selectedSeed then
            return false,"Rotation inactive / selected seed changed"
        end
        if busy or builderNav or guardPaused or dropPause then
            return false,"Movement busy or guarded"
        end
        local point=points.seed
        if not point or point.world~=refs.worldKey()
            or type(point.dropX)~="number" or type(point.dropY)~="number" then
            return false,"Simpan Posisi Drop Seed terlebih dahulu"
        end
        local problem=env.ChliseHubDropRuntime.targetProblem(point)
        if problem then return false,problem end
        local actualX,actualY,actual=pTile()
        if not actual or not actual.grounded then return false,"not grounded" end
        local limit=keepN or 199
        if not rotationSeedReturn and _CHLHelpers.countItem(itemId)<=limit then return true end
        local back=rotationSeedReturn
        if not back then
            if not home or not home.x or not home.y then
                return false,"Farm home unavailable"
            end
            back={x=home.x,y=home.y,seed=itemId}
        end
        if env.ChliseHubMovementOwner and env.ChliseHubMovementOwner~=input then
            return false,"Farm movement still held"
        end
        busy=true
        rotationSeedBusy=true
        local ok,done,reason=pcall(function()
            local bound,why=bindInput()
            if not bound then return false,why end
            if not rotationSeedReturn then
                local hud=findHud()
                if not hud then return false,"HUD.onDrop unavailable" end
                local stand,why=walkToDropTarget(point)
                if not stand then return false,why end
                local faced,err=faceDropTarget(stand)
                if not faced then return false,err end
                release()
                local extra=_CHLHelpers.countItem(itemId)-(keepN or 0)
                if _CHLHelpers.countItem(itemId)>limit and extra>0 then
                    -- Use native drop implementation with inventory ACK.
                    local dropped,dropWhy=dropOne(hud,{
                        kind="seed",id=itemId,amount=extra
                    })
                    if not dropped then return false,dropWhy end
                    env.ChliseHubNoCollectUntil=os.clock()+(tonumber(env.ChliseHubDropNoCollectSec) or 2)
                    -- Report the real landing tile and protect it from the
                    -- PNB collector while Rotation runs.
                    task.wait(0.2)
                    local lx,ly,ln=env.ChliseHubDropRuntime.findLanding(itemId,point)
                    if lx then
                        local reserved=env.ChliseHubReservedDropTiles
                        if type(reserved)=="table" then reserved[lx..","..ly]=true end
                        print("[ROTATION SEED DROP] landed",lx,ly,"| stack",ln,
                            "| target",point.dropX,point.dropY,"| stand",stand.x,stand.y)
                        if lx==stand.x and ly==stand.y then
                            warn("[ROTATION SEED DROP] stack landed on the STAND tile",
                                lx,ly,"| it will be picked up again; move Posisi Drop Seed")
                        end
                    else
                        warn("[ROTATION SEED DROP] landing tile not found near",
                            point.dropX,point.dropY)
                    end
                end
                rotationSeedReturn=back
                print("[ROTATION SEED DROP] confirmed | returning Farm",
                    back.x,back.y,"| stock",_CHLHelpers.countItem(itemId))
            end
            -- A late update can leave inventory full: never falsely
            -- announce that the trip succeeded in this case.
            if _CHLHelpers.countItem(itemId)>limit then
                rotationSeedReturn=nil
                return false,"Seed still above "..limit.."; awaiting inventory confirmation"
            end
            local arrived,why=navApi.walkTo(back.x,back.y)
            if not arrived then return false,why end
            rotationSeedReturn=nil
            print("[ROTATION SEED DROP] home reached",back.x,back.y)
            return true
        end)
        release()
        unhook()
        rotationSeedBusy=false
        busy=false
        if not ok then return false,tostring(done) end
        return done,reason
    end
    -- v1.0.154 AUTO FARM FULL DROP: plain Auto Farm (no Rotation/PNB)
    -- drops a FULL stack (seed or block) at its saved Drop point, then
    -- walks back to `home`. Uses the same native drop + landing guard as
    -- the Rotation seed trip.
    env.ChliseHubDropRuntime.farmDropTrip=function(kind,itemId,home,noReturn)
        if busy or builderNav or guardPaused or dropPause then
            return false,"Movement busy or guarded"
        end
        local point=points[kind]
        if not point or point.world~=refs.worldKey()
            or type(point.dropX)~="number" or type(point.dropY)~="number" then
            return false,"Simpan Posisi Drop "..(kind=="seed" and "Seed" or "Block").." terlebih dahulu"
        end
        local problem=env.ChliseHubDropRuntime.targetProblem(point)
        if problem and kind~="block" then return false,problem end
        if not home or not home.x then return false,"Farm home unavailable" end
        if env.ChliseHubMovementOwner and env.ChliseHubMovementOwner~=input then
            return false,"Farm movement still held"
        end
        busy=true
        farmDropBusy=true
        local ok,done,reason=pcall(function()
            local bound,why=bindInput()
            if not bound then return false,why end
            local hud=findHud()
            if not hud then return false,"HUD.onDrop unavailable" end
            local amount=_CHLHelpers.countItem(itemId)
            if amount>0 then
                local dropped,dropWhy=dropWithBackup(hud,{kind=kind,id=itemId,amount=amount},
                    point,nil,false)
                if not dropped then return false,dropWhy end
            end
            if noReturn then return true end
            local arrived,why3=navApi.walkTo(home.x,home.y)
            if not arrived then return false,"drop ok, return failed: "..tostring(why3) end
            print("[AUTO FARM FULL DROP] back home",home.x,home.y)
            return true
        end)
        release()
        unhook()
        busy=false
        farmDropBusy=false
        if not ok then return false,tostring(done) end
        return done,reason
    end
    local tab=env.ChliseHubPositionsTab or Window:Tab({Title="Posisi",Icon="map-pin"})
    local group=tab:Section({Title="Posisi & Auto Drop",Box=true,Opened=true})
    local currentPosition=group:Paragraph({Title="Posisi Karakter Saat Ini",Desc=positionDesc()})
    local positionStatus=group:Paragraph({Title="Posisi Tersimpan",Desc="Seed: - | Block: - | Break: -"})
    local function updatePointsLabel()
        local function label(k)
            local p=points[k]
            if not p then return "-" end
            if k=="seed" or k=="block" or k=="block2" then
                return "ITEM ("..p.dropX..","..p.dropY..")"
            end
            return "("..p.x..","..p.y..")"
        end
        pcall(function()
            positionStatus:SetDesc("Seed: "..label("seed").." | Block 1: "..label("block").." | Block 2: "..label("block2").." | Break: "..label("breakPoint"))
        end)
    end
    local function savePoint(k)
        recordPoint(k)
        updatePointsLabel()
        if k=="seed" or k=="block" or k=="block2" then
            -- Precompute destination routes as soon as a drop point is set.
            task.spawn(function()
                local p=points[k]
                if p and p.dropX then
                    navApi.routeField(p.dropX-(p.facing or 1),p.dropY)
                end
            end)
        end
    end
    updatePointsLabel()
    group:Button({Title="Simpan Posisi Drop Seed",Desc="Simpan tile lokasi ITEM jatuh",Callback=function() savePoint("seed") end})
    group:Button({Title="Simpan Posisi Drop Block",Desc="Titik pertama untuk menjatuhkan block",Callback=function() savePoint("block") end})
    group:Button({Title="Simpan Posisi Drop Block 2",Desc="Cadangan saat titik pertama tidak menerima drop",Callback=function() savePoint("block2") end})
    group:Button({Title="Hapus Posisi Drop Block 2",Callback=function()
        points.block2=nil;saveDropSettings();updatePointsLabel()
    end})
    group:Button({Title="Simpan Posisi Break",Desc="Titik kembali setelah drop",Callback=function() savePoint("breakPoint") end})

    local function availableDropOptions()
        local counts=inventoryCounts() or {}
        local options={}
        for id,n in pairs(counts) do
            if n>0 and category(id) then
                local item=rawget(db,id)
                local name=(type(item)=="table" and rawget(item,"name")) or ("Item "..id)
                options[#options+1]=tostring(name).." ["..id.."]"
            end
        end
        table.sort(options)
        return options
    end
    local function parseSelectedDrop(values)
        local chosen={}
        if type(values)=="string" then values={values} end
        if type(values)=="table" then
            for k,v in pairs(values) do
                local str
                if type(k)=="number" then str=v
                elseif v==true then str=k
                end
                local id=tonumber(tostring(str or ""):match("%[(%d+)%]$"))
                if id and category(id) then chosen[id]=true end
            end
        end
        selectedDropIds=chosen
        saveDropSettings()
        local count=0
        for _ in pairs(chosen) do count+=1 end
        statusUpdate("Item Auto Drop terpilih: "..count)
    end
    local initialOptions=availableDropOptions()
    local initialSelected={}
    for _,label in ipairs(initialOptions) do
        local id=tonumber(tostring(label):match("%[(%d+)%]$"))
        if id and selectedDropIds[id] then
            initialSelected[#initialSelected+1]=label
        end
    end
    local restoringDropUI=true
    local selectionDropdown=group:Dropdown({
        Title="Pilih Item Auto Drop",
        Desc="Multi-select | hanya item yang dipilih boleh dibuang",
        Values=initialOptions,
        Value=initialSelected,
        Multi=true,
        AllowNone=true,
        Callback=function(v)
            if not restoringDropUI then parseSelectedDrop(v) end
        end
    })
    restoringDropUI=false
    group:Button({Title="Refresh Daftar Item",Desc="Muat ulang item dari inventory",Callback=function()
        local opts=availableDropOptions()
        -- Different WindUI builds may use different dropdown refresh APIs.
        local ok=pcall(function() selectionDropdown:Refresh(opts) end)
        if not ok then ok=pcall(function() selectionDropdown:Refresh({Values=opts}) end) end
        if not ok then statusUpdate("Refresh tidak didukung WindUI ini; re-execute untuk daftar baru")
        else statusUpdate("Daftar item diperbarui") end
    end})
    group:Slider({
        Title="Jumlah Pemicu Auto Drop",
        Desc="Drop item terpilih saat mencapai batas ini (maksimal 200)",
        Value={Min=1,Max=200,Default=threshold},
        Step=1,
        Callback=function(v)
            threshold=math.clamp(math.floor(tonumber(v) or 199),1,200)
            saveDropSettings()
            statusUpdate("Batas Auto Drop: "..threshold.."/200 per item")
        end
    })
    control=group:Toggle({Title="Auto Drop",Desc="Pause Farm + PNB, drop item terpilih, kembali ke posisi Farm terakhir & resume",Value=enabled,
        Callback=function(on)
            toggleRevision+=1
            enabled=on
            saveDropSettings()
            if not on then
                dropRetryAt=0
                tripFailures=0
                pendingReturn=nil
                returningHome=false
                dropPause=false
                unhook()
                statusUpdate("OFF")
            else
                dropRetryAt=0
                tripFailures=0
                if next(selectedDropIds)==nil then
                    statusUpdate("ON (WAIT) | Pilih Seed/Block di dropdown")
                elseif not points.breakPoint and not
                    (env.ChliseHubFarmRuntime and env.ChliseHubFarmRuntime.running
                        and env.ChliseHubFarmRuntime.running()) then
                    statusUpdate("ON (WAIT) | Simpan Break atau mulai Farm")
                else
                    statusUpdate("ON | Drop Seed/Block terpilih saat >= "..threshold.."/200")
                end
            end
        end
    })
    status=group:Paragraph({Title="Status Auto Drop",
        Desc=enabled and "ON (restored) | Memantau seed/block terpilih"
            or "OFF | Atur Drop Seed/Block, pilih item; Farm menyimpan posisi pulang"})
    -- Build navigation only when a destination is used.
    task.spawn(function()
        local lastX,lastY=nil,nil
        while env.ChliseHubDropGeneration==generation do
            local x,y=pTile()
            if x and (x~=lastX or y~=lastY) then
                lastX,lastY=x,y
                pcall(function() currentPosition:SetDesc("X: "..x.." | Y: "..y) end)
            end
            task.wait(0.5)
        end
    end)
    task.spawn(function()
        while env.ChliseHubDropGeneration==generation do
            task.wait(dropPause and 0.12 or 0.35)
            if enabled and not busy and not guardPaused
                and not env.ChliseHubDirtProduction
                and not (env.ChliseHubWorldBuilder and env.ChliseHubWorldBuilder.running())
                and os.clock()>=dropRetryAt then
                local items,reason=findPending()
                -- A late native inventory update can complete a pending drop;
                -- still return to the original Farm point before resuming.
                if dropPause and not returningHome
                    and type(items)=="table" and #items==0
                    and anySelectedFull()==false then
                    if pendingReturn then
                        returningHome=true
                        print("[V68 AUTO DROP] Inventory reconciled | returning to saved Farm")
                    else
                        -- No Farm trip was active when the drop started.
                        -- A late inventory update must not leave the
                        -- next Auto Farm session permanently paused.
                        dropPause=false
                        tripFailures=0
                        dropRetryAt=os.clock()+1
                        statusUpdate("Inventory below threshold | stale pause cleared")
                    end
                end
                if returningHome then items={} end
                if not items then
                    -- Temporary inventory discovery failure must never
                    -- switch the user's Auto Drop toggle OFF.
                    if os.clock()-lastReadWarn>=8 then
                        lastReadWarn=os.clock()
                        statusUpdate(reason.." | retry")
                    end
                    dropRetryAt=os.clock()+3
                elseif #items>0 or returningHome then
                    busy=true
                    dropPause=true
                    local ownRevision=toggleRevision
                    local farm=env.ChliseHubFarmRuntime
                    local farmRunning=farm and type(farm.running)=="function" and farm.running()
                    local home=pendingReturn
                    if returningHome then
                        statusUpdate("RETURNING HOME | Farm remains PAUSED")
                    else
                        statusUpdate("PAUSE FARM/PNB | "..#items..
                            " selected item(s) >= "..threshold.."/200")
                    end
                    -- Wait for the farm's short movement hook to release. Farm
                    -- checks dropPause every step and will yield ownership.
                    local untilAt=os.clock()+3.5
                    while env.ChliseHubMovementOwner
                        and env.ChliseHubMovementOwner~=input
                        and os.clock()<untilAt and not guardPaused do
                        task.wait(0.07)
                    end
                    local free=not env.ChliseHubMovementOwner
                        or env.ChliseHubMovementOwner==input
                    -- Record the return point only AFTER the farm has released
                    -- movement and landed, avoiding an unreachable mid-air goal.
                    if free and farmRunning and not home and not guardPaused then
                        local landUntil=os.clock()+2.5
                        repeat
                            local hx,hy,body=pTile()
                            if hx and body and body.grounded then
                                home={x=hx,y=hy,world=refs.worldKey()}
                                pendingReturn=home
                                break
                            end
                            task.wait(0.07)
                        until os.clock()>=landUntil
                    end
                    local ok,done,why
                    if free and not guardPaused and enabled
                        and ownRevision==toggleRevision
                        and (not farmRunning or home or points.breakPoint) then
                        ok,done,why=pcall(runTrip,items,home)
                    else
                        ok,done,why=true,false,"Movement busy / not grounded / Guard active"
                    end
                    unhook()
                    busy=false
                    if not enabled or ownRevision~=toggleRevision then
                        -- The user switched OFF or changed toggle state
                        -- during route movement / inventory wait. The
                        -- completed coroutine must never re-enable pause.
                        dropPause=false
                        pendingReturn=nil
                        returningHome=false
                        dropRetryAt=0
                        print("[V68 AUTO DROP] CANCELED by toggle change | pause released")
                    else
                        if ok and done and anySelectedFull()~=false then
                            done=false
                            why="Selected inventory not confirmed below threshold"
                            returningHome=false
                        end
                        if ok and done then
                            tripFailures=0
                            dropRetryAt=os.clock()+1.5
                            pendingReturn=nil
                            returningHome=false
                            statusUpdate("Drop + return confirmed | RESUME FARM")
                            dropPause=false
                        else
                            -- Keep Farm stopped while a genuinely full
                            -- selected stack still needs a trip.
                            tripFailures+=1
                            dropRetryAt=os.clock()+math.min(45,5*tripFailures)
                            dropPause=true
                            statusUpdate((returningHome
                                and "RETURN HOME RETRY " or "AUTO DROP RETRY ")..
                                tripFailures.." | "..
                                tostring(guardPaused and "Dijeda Penjaga" or
                                    (ok and why or done))..
                                (returningHome and " | Drop sudah sukses, tanpa drop ulang"
                                    or " | Auto Drop tetap ON")..
                                " | coba lagi "..math.ceil(
                                    dropRetryAt-os.clock()).."s")
                        end
                    end
                end
            end
        end
        unhook()
    end)
    print("[V68] Auto Drop v1.0.30 | FULL WORLD MAP + cached shortest routes + PAUSE LOCK")
    end -- initializeAutoDropV68
    initializeAutoDropV68()
end


--==================================================
-- Visual Name Spoof (LOCAL ONLY, never sends network changes)
-- Separate function scope to limit Luau local registers.
--==================================================
do
    local function initializeNameSpoof()
        local service=game:GetService("TextService")
        local gui=playerGui
        local old=env.ChliseHubNameSpoof
        if type(old)=="table" and type(old.stop)=="function" then
            pcall(old.stop)
        end
        local prefs=env.ChliseHubNameSpoofSaved or {}
        local value=tostring(prefs.name or player.DisplayName or player.Name)
        value=value:sub(1,32)
        local active=prefs.enabled==true
        local session={}
        local holders={}
        local status
        -- Game native nametag renders glyph images (BitmapText).
        -- Arcade approximates the original pixel lettering in a TextLabel.
        local font=Enum.Font.Arcade
        local function glyphSignature(holder)
            local bitmap=holder and holder:FindFirstChild("BitmapText")
            if not bitmap then return nil end
            local glyphs={}
            for _,obj in ipairs(bitmap:GetChildren()) do
                if obj:IsA("ImageLabel") then
                    glyphs[#glyphs+1]=obj
                end
            end
            if #glyphs==0 then return nil end
            table.sort(glyphs,function(a,b)
                return a.Position.X.Offset<b.Position.X.Offset
            end)
            local id={}
            for _,g in ipairs(glyphs) do
                id[#id+1]=g.Image..":"..tostring(g.ImageRectOffset)
            end
            return table.concat(id,"|")
        end
        -- Cache expensive nametag scans; reduce GUI traversal load.
        local lastTagSearch=0
        local cachedTag=nil
        local function ownNameHolders()
            local chat=gui:FindFirstChild("ChatGui")
            -- 2026-11 build: the nametag is drawn by the renderer state's
            -- tagName object (ArmDiag: tagName.frame Instance, glyph atlas).
            local st=env.ChliseHubAnimation and env.ChliseHubAnimation.state
            local tn=type(st)=="table" and rawget(st,"tagName")
            local fr=type(tn)=="table" and rawget(tn,"frame")
            if typeof(fr)=="Instance" and fr:IsA("GuiObject") and fr.Parent then
                local hud0=chat and chat:FindFirstChild("HUD")
                local panel0=hud0 and hud0:FindFirstChild("PlayerPanel")
                return fr,panel0 and panel0:FindFirstChild("Name")
            end
            local hud=chat and chat:FindFirstChild("HUD")
            local panel=hud and hud:FindFirstChild("PlayerPanel")
            local panelName=panel and panel:FindFirstChild("Name")
            local gameGui=gui:FindFirstChild("GameGui")
            local gameWorld=gameGui and gameGui:FindFirstChild("World")
            local camera=gameWorld and gameWorld:FindFirstChild("Camera")
            local tag=camera and camera:FindFirstChild("NameTag")
            if tag and tag:FindFirstChild("BitmapText") then
                cachedTag=tag
                return tag,panelName
            end
            if cachedTag and cachedTag.Parent
                and cachedTag:FindFirstChild("BitmapText") then
                return cachedTag,panelName
            end
            if os.clock()-lastTagSearch<3 then return nil,panelName end
            lastTagSearch=os.clock()
            -- Some builds reparent the nametag beneath another Frame.
            -- Match its native glyph signature to OUR PlayerPanel Name.
            local signature=glyphSignature(panelName)
            if gameGui and signature then
                local found,seen=nil,0
                local visited=0
                for _,node in ipairs(gameGui:GetDescendants()) do
                    visited+=1
                    if visited>4500 then break end
                    if node:IsA("Frame") and node:FindFirstChild("BitmapText")
                        and node.AnchorPoint.X==0.5 and node.AnchorPoint.Y==1
                        and glyphSignature(node)==signature then
                        found=node
                        seen+=1
                        if seen>1 then break end
                    end
                end
                if seen==1 then tag=found end
            end
            cachedTag=tag
            return tag,panelName
        end
        local function restore(entry)
            if not entry then return end
            pcall(function() entry.label:Destroy() end)
            if entry.hiddenImgs then
                for d,t in pairs(entry.hiddenImgs) do
                    pcall(function() if d.Parent then d.ImageTransparency=t end end)
                end
                entry.hiddenImgs=nil
            end
            if entry.bitmap and entry.bitmap.Parent then
                pcall(function() entry.bitmap.Visible=entry.wasVisible end)
            end
            if entry.tag and entry.holder and entry.holder.Parent
                and entry.originalSize then
                pcall(function()
                    entry.holder.Size=entry.originalSize
                    local wr=entry.holder:FindFirstChild("Wrench")
                    if wr and entry.wrenchPosition then
                        wr.Position=entry.wrenchPosition
                    end
                end)
            end
        end
        local function stop()
            active=false
            for kind,entry in pairs(holders) do
                restore(entry)
                holders[kind]=nil
            end
        end
        session.stop=stop
        env.ChliseHubNameSpoof=session
        local function paint(kind,holder,isTag)
            local oldEntry=holders[kind]
            if oldEntry and (oldEntry.holder~=holder
                or not oldEntry.label.Parent) then
                restore(oldEntry)
                holders[kind]=nil
                oldEntry=nil
            end
            if not holder or not holder:IsA("GuiObject") then return end
            local bitmap=holder:FindFirstChild("BitmapText")
            -- 2026-11 build: glyph images sit straight in the frame. Use a
            -- stand-in so the rest of paint() works; glyphs hidden below.
            local glyphMode=false
            if not bitmap then
                glyphMode=true
                bitmap={Visible=false,Parent=holder}
            end
            local entry=oldEntry
            if not entry then
                local label=Instance.new("TextLabel")
                label.Name="ChliseHubVisualName"
                label.BackgroundTransparency=1
                label.Font=font
                label.TextColor3=Color3.new(1,1,1)
                label.TextStrokeTransparency=0.25
                label.TextStrokeColor3=Color3.fromRGB(16,18,25)
                label.ZIndex=1017
                label.Parent=holder
                entry={holder=holder,bitmap=bitmap,
                    wasVisible=bitmap.Visible,label=label,
                    tag=isTag,originalSize=holder.Size}
                local wr=holder:FindFirstChild("Wrench")
                entry.wrenchPosition=wr and wr.Position
                holders[kind]=entry
            end
            if entry.bitmap~=bitmap then
                if entry.bitmap and entry.bitmap.Parent then
                    pcall(function() entry.bitmap.Visible=entry.wasVisible end)
                end
                entry.bitmap=bitmap
                entry.wasVisible=bitmap.Visible
            end
            local changed=entry.label.Text~=value or entry.layoutReady~=true
            if changed then
                entry.label.Text=value
                if isTag then
                    local size=22
                    entry.label.TextSize=size
                    entry.label.TextScaled=false
                    entry.label.AnchorPoint=Vector2.new(0.5,0.5)
                    entry.label.Position=UDim2.fromScale(0.5,0.5)
                    local ok,w=pcall(function()
                        return service:GetTextSize(value,size,font,Vector2.new(2000,200)).X
                    end)
                    entry.width=math.clamp((ok and w or #value*size*0.6)+10,24,460)
                else
                    entry.label.TextSize=21
                    entry.label.TextScaled=true
                    entry.label.AnchorPoint=Vector2.new(0,0)
                    entry.label.Position=UDim2.fromOffset(2,0)
                    entry.label.Size=UDim2.new(1,-4,1,0)
                    entry.label.TextXAlignment=Enum.TextXAlignment.Left
                end
                entry.layoutReady=true
            end
            if isTag then
                local width=entry.width or 32
                local height=math.max(28,holder.Size.Y.Offset)
                if entry.label.Size.X.Offset~=width
                    or entry.label.Size.Y.Offset~=height then
                    entry.label.Size=UDim2.fromOffset(width,height)
                end
                if holder.Size.X.Offset~=width then
                    holder.Size=UDim2.fromOffset(width,holder.Size.Y.Offset)
                end
                local wrench=holder:FindFirstChild("Wrench")
                if wrench and wrench.Position.X.Offset~=width+4 then
                    wrench.Position=UDim2.fromOffset(width+4,wrench.Position.Y.Offset)
                end
            end
            if bitmap.Visible then bitmap.Visible=false end
            if glyphMode then
                entry.hiddenImgs=entry.hiddenImgs or {}
                local wrench=holder:FindFirstChild("Wrench")
                for _,d in ipairs(holder:GetDescendants()) do
                    if (d:IsA("ImageLabel") or d:IsA("ImageButton"))
                        and not (wrench and (d==wrench or d:IsDescendantOf(wrench))) then
                        if entry.hiddenImgs[d]==nil then entry.hiddenImgs[d]=d.ImageTransparency end
                        if d.ImageTransparency~=1 then d.ImageTransparency=1 end
                    end
                end
            end
        end
        -- 2026-11 build (NameDiag): the nametag is a glyph-atlas object
        -- state.tagName {text, redraw, frame, color, outlineColor, atlas}.
        -- Spoof NATIVELY: set .text and let the game redraw it with its own
        -- font, colour and outline; mirror the glyphs into PlayerPanel.Name.
        local native={}
        -- NameDiag2: tagName is a Shared.BitmapText object; its class method
        -- set(self,text) lays the glyphs out (redraw does not). Spoof by an
        -- instance-level set() wrapper so every native re-set keeps our text.
        local function tagObj()
            local st=env.ChliseHubAnimation and env.ChliseHubAnimation.state
            local tn=type(st)=="table" and rawget(st,"tagName")
            if type(tn)~="table" or typeof(rawget(tn,"frame"))~="Instance" then return nil end
            local mt=getmetatable(tn)
            local idx=type(mt)=="table" and (type(mt.__index)=="table" and mt.__index or mt)
            local set=idx and rawget(idx,"set")
            if type(set)~="function" then return nil end
            return tn,set
        end
        local function panelBitmap()
            local chat=gui:FindFirstChild("ChatGui")
            local hud=chat and chat:FindFirstChild("HUD")
            local panel=hud and hud:FindFirstChild("PlayerPanel")
            local nm=panel and panel:FindFirstChild("Name")
            return nm and nm:FindFirstChild("BitmapText")
        end
        local function mirrorPanel(src,dst)
            if src==dst then return end
            for _,c in ipairs(dst:GetChildren()) do
                if c:IsA("ImageLabel") then c:Destroy() end
            end
            for _,c in ipairs(src:GetChildren()) do
                if c:IsA("ImageLabel") then c:Clone().Parent=dst end
            end
            dst.Size=src.Size
        end
        local function nativeApply()
            local tn,classSet=tagObj()
            if not tn then return false end
            if native.tn~=tn then
                native.tn=tn
                native.classSet=classSet
                native.origText=rawget(tn,"text")
                if rawget(tn,"redraw") and debug and debug.info then
                    -- undo the v1.0.118 redraw wrapper if still installed
                    local ok,src=pcall(debug.info,tn.redraw,"s")
                    if ok and tostring(src):find("ChliseHub",1,true) and native.origRedraw then
                        tn.redraw=native.origRedraw
                    end
                end
                rawset(tn,"set",function(self,text,...)
                    if env.ChliseHubNameSpoof==session and active then text=value end
                    return classSet(self,text,...)
                end)
                native.drawn=nil
            end
            if native.drawn~=value or rawget(tn,"text")~=value then
                local ok,err=pcall(classSet,tn,value)
                if not ok then
                    warn("[CHLISE VISUAL SPOOF] set failed:",err)
                    return false
                end
                native.drawn=value
                local bt=panelBitmap()
                if bt and bt~=tn.frame then
                    if not native.panelSaved then
                        native.panelSaved={size=bt.Size,kids={}}
                        for _,c in ipairs(bt:GetChildren()) do
                            if c:IsA("ImageLabel") then
                                native.panelSaved.kids[#native.panelSaved.kids+1]=c:Clone()
                            end
                        end
                        native.panelBt=bt
                    end
                    pcall(mirrorPanel,tn.frame,bt)
                end
                if native.logged~=value then
                    native.logged=value
                    print("[CHLISE VISUAL SPOOF] native set |",value)
                end
            end
            -- the game can re-set the panel name on its own: re-mirror
            local bt=native.panelBt
            if bt and bt.Parent and tn.frame then
                local a1=bt:FindFirstChildOfClass("ImageLabel")
                local b1=tn.frame:FindFirstChildOfClass("ImageLabel")
                if a1 and b1 and (a1.ImageRectOffset~=b1.ImageRectOffset
                    or #bt:GetChildren()~=#tn.frame:GetChildren()) then
                    pcall(mirrorPanel,tn.frame,bt)
                end
            end
            return true
        end
        local function nativeRestore()
            local tn=native.tn
            if tn then
                pcall(function() rawset(tn,"set",nil) end)
                if native.classSet and native.origText then
                    pcall(native.classSet,tn,native.origText)
                end
            end
            local bt,sv=native.panelBt,native.panelSaved
            if bt and sv and bt.Parent then
                pcall(function()
                    for _,c in ipairs(bt:GetChildren()) do
                        if c:IsA("ImageLabel") then c:Destroy() end
                    end
                    for _,c in ipairs(sv.kids) do c:Clone().Parent=bt end
                    bt.Size=sv.size
                end)
            end
            native={}
        end
        local oldStop=session.stop
        session.stop=function() nativeRestore() oldStop() end
        local tab=Window:Tab({Title="Visual Spoof",Icon="user-round"})
        local box=tab:Section({Title="Local Name Spoof",Box=true,Opened=true})
        status=box:Paragraph({Title="Visual Spoof",Desc="Only visible on your client"})
        local function persist()
            env.ChliseHubNameSpoofSaved={enabled=active,name=value}
        end
        local function refreshStatus()
            pcall(function()
                status:SetDesc((active and "ON" or "OFF")..
                    " | "..value.." | Local display only")
            end)
        end
        box:Input({
            Title="Spoof Name",
            Desc="Name above character and in local player panel",
            Value=value,
            Placeholder="Type display name",
            Callback=function(name)
                local v=tostring(name or ""):gsub("^%s+",""):gsub("%s+$","")
                if v~="" then
                    value=v:sub(1,32)
                    persist()
                    refreshStatus()
                end
            end
        })
        box:Toggle({Title="Enable Visual Name Spoof",Value=active,
            Callback=function(on)
                active=on==true
                persist()
                if not active then
                    nativeRestore()
                    for kind,e in pairs(holders) do
                        restore(e)
                        holders[kind]=nil
                    end
                end
                refreshStatus()
            end
        })
        refreshStatus()
        task.spawn(function()
            while env.ChliseHubNameSpoof==session do
                if active then
                    if not nativeApply() then
                        local tag,panel=ownNameHolders()
                        paint("tag",tag,true)
                        paint("panel",panel,false)
                    end
                end
                task.wait(0.45)
            end
        end)
        print("[CHLISE VISUAL SPOOF] Ready | local name display only")
    end
    local function runNameSpoof(attempt)
        local co=coroutine.create(function()
            local ok,why=pcall(initializeNameSpoof)
            if not ok then
                warn("[CHLISE VISUAL SPOOF]",why)
                if attempt<2 then
                    task.delay(2,function()
                        print("[CHLISE VISUAL SPOOF] retry in fresh thread")
                        runNameSpoof(attempt+1)
                    end)
                end
            end
        end)
        local ok,err=coroutine.resume(co)
        if not ok then warn("[CHLISE VISUAL SPOOF]",err) end
    end
    runNameSpoof(1)
end

--==================================================
-- 9. GROW SCAN | READ-ONLY WORLD ITEM / TREE / DROP REPORT
-- Manual scan is coroutine-budgeted to avoid Farm FPS spikes.
--==================================================
do
    local tab=Window:Tab({Title="Grow Scan",Icon="scan-search"})
    local group=tab:Section({Title="World Scanner",Box=true,Opened=true})
    group:Paragraph({Title="Read-only scanner",
        Desc="World Trees (planted crops) and World Drops only. Reads existing world crops too; inventory is excluded."})
    local info=group:Paragraph({Title="Status",Desc="Ready | press Scan World"})
    local summary=group:Paragraph({Title="Summary",Desc="No scan yet"})
    local treeResult=group:Paragraph({Title="World Trees",Desc="No tree scan yet"})
    local result=group:Paragraph({Title="World Drops",Desc="No world drops scanned yet"})
    local filter=""
    local latest=nil
    local runningScan=false
    local scanThread
    env.ChliseHubScanRuntime={stop=function()
        if scanThread and coroutine.status(scanThread)~="dead" then task.cancel(scanThread) end
        runningScan=false
    end}
    local lastFinished=0
    group:Input({Title="Item name or ID filter",Placeholder="Example: pepper / 1352",
        Value="",Callback=function(v)
            filter=tostring(v or "")
        end})
    local function treeName(id)
        local raw=type(db[id])=="table" and tostring(db[id].name or "")
            or ("Item "..tostring(id))
        -- The world FG uses the seed ID for an already-planted tree.
        -- Rename for DISPLAY only; never change the actual item ID.
        local trimmed=raw:gsub("%s+[Ss][Ee][Ee][Dd]$","")
        return trimmed.." Tree"
    end
    local function showResults()
        if not latest then return end
        local needle=filter:lower()
        local drops,trees={},{}
        for id,r in pairs(latest.items) do
            local name=type(db[id])=="table" and tostring(db[id].name or "")
                or ("Item "..tostring(id))
            local plantedName=treeName(id)
            local matches=needle=="" or name:lower():find(needle,1,true)
                or plantedName:lower():find(needle,1,true)
                or tostring(id):find(needle,1,true)
            if matches then
                if (r.drops or 0)>0 then
                    drops[#drops+1]={id=id,name=name,qty=r.drops}
                end
                if (r.seeds or 0)>0 then
                    trees[#trees+1]={id=id,name=plantedName,total=r.seeds,
                        ready=r.ready or 0,growing=r.growing or 0,
                        unknown=r.unknown or 0}
                end
            end
        end
        table.sort(drops,function(a,b)
            if a.qty==b.qty then return a.id<b.id end
            return a.qty>b.qty
        end)
        table.sort(trees,function(a,b)
            if a.total==b.total then return a.id<b.id end
            return a.total>b.total
        end)
        local dropLines={}
        for i=1,math.min(#drops,20) do
            local r=drops[i]
            dropLines[#dropLines+1]=("%s | %d"):format(r.name,r.qty)
        end
        local treeLines={}
        for i=1,math.min(#trees,20) do
            local r=trees[i]
            treeLines[#treeLines+1]=("%s | Total %d | Ready %d | Growing %d | Unknown %d")
                :format(r.name,r.total,r.ready,r.growing,r.unknown)
        end
        local dropDesc=#dropLines>0 and table.concat(dropLines,"\n")
            or "No world drops found"
        local treeDesc=#treeLines>0 and table.concat(treeLines,"\n")
            or "No planted trees found"
        if #drops>20 then dropDesc=dropDesc.."\n... more in console (Print All)" end
        if #trees>20 then treeDesc=treeDesc.."\n... more in console (Print All)" end
        pcall(function() result:SetDesc(dropDesc) end)
        pcall(function() treeResult:SetDesc(treeDesc) end)
        print("[GROW SCAN FILTER]",filter~="" and filter or "ALL",
            "| tree types",#trees,"| drop types",#drops)
    end
    local function scan()
        if runningScan then
            print("[GROW SCAN] Already scanning")
            return
        end
        if os.clock()-lastFinished<1 then return end
        runningScan=true
        scanThread=task.spawn(function()
            local started=os.clock()
            local ok,err=pcall(function()
                pcall(function() info:SetDesc("Scanning...") end)
                local w=refs.world
                if type(w)~="table" or type(w.w)~="number"
                    or type(w.h)~="number" then error("World not ready") end
                local stats={items={},fg=0,bg=0,drops=0,
                    trees=0,ready=0,growing=0,unknown=0}
                local function item(id)
                    id=tonumber(id)
                    if not id or id<=0 then return nil end
                    local r=stats.items[id]
                    if not r then
                        r={fg=0,bg=0,drops=0,seeds=0,
                            ready=0,growing=0,unknown=0}
                        stats.items[id]=r
                    end
                    return r
                end
                -- Prefer the same native timestamp map used by Auto Farm.
                -- No getgc scanning: it would stall the game.
                local trees
                local look=rawget(w,"treeLook")
                local getups=debug and debug.getupvalues
                if type(look)=="function" and type(getups)=="function" then
                    local okU,ups=pcall(getups,look)
                    if okU and type(ups)=="table" then
                        for _,up in pairs(ups) do
                            if type(up)=="table" then
                                local candidate=rawget(up,"trees")
                                if type(candidate)=="table" then
                                    trees=candidate;break
                                end
                            end
                        end
                    end
                end
                local serverNow=workspace:GetServerTimeNow()
                for y=0,w.h-1 do
                    local fg=type(w.fg)=="table" and w.fg[y]
                    local bg=type(w.bg)=="table" and w.bg[y]
                    for x=0,w.w-1 do
                        local id=type(fg)=="table" and tonumber(fg[x])
                        local entry=item(id)
                        if entry then
                            entry.fg+=1;stats.fg+=1
                            local meta=db[id]
                            if type(meta)=="table" and meta.kind=="seed" then
                                entry.seeds+=1;stats.trees+=1
                                local timestamp
                                if trees then
                                    local t=trees[y*w.w+x]
                                    if type(t)=="number" then timestamp=t
                                    elseif type(t)=="table" then
                                        timestamp=tonumber(t.p)
                                    end
                                end
                                local grow=type(meta)=="table" and tonumber(meta.grow)
                                if type(timestamp)=="number" and grow and grow>=0 then
                                    if timestamp+grow<=serverNow then
                                        entry.ready+=1;stats.ready+=1
                                    else
                                        entry.growing+=1;stats.growing+=1
                                    end
                                else
                                    entry.unknown+=1;stats.unknown+=1
                                end
                            end
                        end
                        local bId=type(bg)=="table" and tonumber(bg[x])
                        local bEntry=item(bId)
                        if bEntry then bEntry.bg+=1;stats.bg+=1 end
                    end
                    if y%4==3 then
                        if env.ChliseHubBootGuard
                            and env.ChliseHubBootGuard.version~=env.ChliseHubDisplayVersion then
                            error("Scanner session replaced")
                        end
                        task.wait()
                    end
                end
                local list=rawget(w,"dropList")
                if type(list)=="function" then
                    local okD,drops=pcall(list)
                    if okD and type(drops)=="table" then
                        local processed=0
                        for _,drop in pairs(drops) do
        if _CHLHelpers.isHiddenCollectDrop(drop) then continue end
                            if type(drop)=="table" and (tonumber(drop.n) or 0)>0 then
                                local r=item(drop.id)
                                if r then
                                    r.drops+=(tonumber(drop.n) or 0)
                                    stats.drops+=(tonumber(drop.n) or 0)
                                end
                            end
                            processed+=1
                            if processed%350==0 then task.wait() end
                        end
                    end
                end
                latest=stats
                lastFinished=os.clock()
                local total=0
                for _ in pairs(stats.items) do total+=1 end
                local textLine=("World %s | %dx%d | Trees %d (ready %d, growing %d, unknown %d) | World Drops %d"):format(
                    tostring(rawget(w,"name") or "?"),w.w,w.h,
                    stats.trees,stats.ready,stats.growing,stats.unknown,stats.drops)
                pcall(function() summary:SetDesc(textLine) end)
                pcall(function() info:SetDesc(
                    ("Complete in %.2fs | %d item IDs"):format(os.clock()-started,total))
                end)
                print("[GROW SCAN SUMMARY]",textLine)
                showResults()
                print("[GROW SCAN] Ready. World Trees and World Drops are separate.")
            end)
            runningScan=false
            if not ok then
                warn("[GROW SCAN ERROR]",err)
                pcall(function() info:SetDesc("Scan failed: "..tostring(err)) end)
            end
        end)
    end
    group:Button({Title="Scan World",Callback=scan})
    group:Button({Title="Apply Filter",Callback=showResults})
    group:Button({Title="Print All to Console",Callback=function()
        if not latest then
            print("[GROW SCAN] Run Scan World first");return
        end
        local ids={}
        for id,r in pairs(latest.items) do
            if (r.drops or 0)>0 or (r.seeds or 0)>0 then
                ids[#ids+1]=id
            end
        end
        table.sort(ids)
        for _,id in ipairs(ids) do
            local r=latest.items[id]
            if (r.seeds or 0)>0 then
                print("[GROW SCAN TREE]",id,treeName(id),
                    "TOTAL",r.seeds,"READY",r.ready,
                    "GROWING",r.growing,"UNKNOWN",r.unknown)
            end
            if (r.drops or 0)>0 then
                local name=type(db[id])=="table" and tostring(db[id].name or "")
                    or ("Item "..id)
                print("[GROW SCAN DROP]",id,name,"QTY",r.drops)
            end
        end
        print("[GROW SCAN]",#ids,"tree/drop item IDs printed")
    end})
end

--==================================================
-- WORLD TAB | manual movement, native actions, 5x5 player-relative
do
    local tab=Window:Tab({Title="World",Icon="earth"})
    local group=tab:Section({Title="Auto Clear World",Box=true,Opened=true})
    group:Paragraph({Title="Clear World",Desc="Aktifkan toggle untuk membersihkan FG/BG. Memakai pijakan yang tersedia dan Dirt tambahan hanya untuk akses yang diperlukan."})
    local statusUI=group:Paragraph({Title="Status",Desc="OFF"})
    local chosen=nil
    local active=false
    local worldControl={updating=false}
    function worldControl.sync()
        if not worldControl.toggle then return end
        worldControl.updating=true
        pcall(function() worldControl.toggle:Set(active) end)
        worldControl.updating=false
    end
    local revision=0
    local placed,cleared=0,0
    local punch=nil
    local function tell(v)
        print("[WORLD ACTION]",v)
        env.ChliseHubActivityText("World",v)
        pcall(function() statusUI:SetDesc(tostring(v)) end)
    end
    local function stop(reason)
        revision+=1
        active=false
        worldControl.sync()
        tell("OFF | "..tostring(reason).." | placed "..placed.." | cleared "..cleared)
    end
    env.ChliseHubWorldAction={stop=stop,running=function() return active end}
    local function available()
        local result={}
        for id,meta in pairs(db) do
            id=tonumber(id)
            if id and type(meta)=="table"
                and (meta.platform==true or tostring(meta.name or ""):lower()=="dirt")
                and not meta.background and not meta.lock and not meta.area
                and not meta.display and not meta.vend then
                result[#result+1]={id=id,label=tostring(meta.name or id).." ["..id.."]",
                    dirt=tostring(meta.name or ""):lower()=="dirt"}
            end
        end
        table.sort(result,function(a,b)
            if a.dirt~=b.dirt then return a.dirt end
            return a.label<b.label
        end)
        return result
    end
    local function extract(v)
        if type(v)=="table" then v=v.Value or v[1] or v.Selected end
        return tonumber(tostring(v or ""):match("%[(%d+)%]$"))
    end
    local materials=available()
    local labels={}
    for _,item in ipairs(materials) do
        labels[#labels+1]=item.label
    end
    chosen=materials[1] and materials[1].id or nil
    local occupied -- forward declaration: Builder callback captures this local
    -- Auto Dirt/Platform Farm Builder V1. One private state table: no
    -- large collection of new top-level local registers or nested globals.
    local builder={active=false,rev=0,width=30,rows=4,gap=3,
        placed=0,existing=0,deferred=0,blocked=0,dug=0,progressAt=0}
    builder.breakConfirmMs=math.clamp(tonumber(env.ChliseHubDirtConfirmMs) or 450,450,800)
    local builderSection=tab:Section({Title="Auto Dirt Farm Builder",Box=true,Opened=true})
    local materialDrop
    materialDrop=builderSection:Dropdown({Title="Farm Material: Dirt / All Platforms",
        Desc="Pilih Dirt atau Platform. Block kosong akan diproduksi dari seed pasangan material.",
        Values=#labels>0 and labels or {"(no material found)"},
        Value=labels[1] or "(no material found)",
        SearchBarEnabled=true,MenuWidth=250,
        Callback=function(v)
            local id=extract(v)
            local meta=id and db[id]
            if meta and (meta.platform==true
                or tostring(meta.name or ""):lower()=="dirt") then
                chosen=id
                print("[DIRT FARM MATERIAL]", "Material "..tostring(meta.name).." | stock ".._CHLHelpers.countItem(id))
            end
        end})
    builderSection:Button({Title="Refresh Material List",Callback=function()
        materials=available()
        labels={}
        local selectedLabel=nil
        for _,entry in ipairs(materials) do
            labels[#labels+1]=entry.label
            if entry.id==chosen then selectedLabel=entry.label end
        end
        if not selectedLabel then
            chosen=materials[1] and materials[1].id
            selectedLabel=materials[1] and materials[1].label
        end
        pcall(function()
            materialDrop:Refresh(#labels>0 and labels or {"(no material found)"},true)
        end)
        print("[DIRT FARM MATERIAL]", "Materials "..#labels.." | "..tostring(selectedLabel))
    end})
    builderSection:Slider({
        Title="Konfirmasi Break (ms)",
        Desc="Jeda memastikan tile tetap kosong. Lebih kecil lebih cepat; naikkan jika block muncul kembali. Berlaku saat berjalan.",
        Value={Min=450,Max=800,Default=builder.breakConfirmMs},
        Step=50,
        Callback=function(v)
            v=tonumber(v)
            if not v or v~=v then return end
            if builder.breakConfirmMs==math.clamp(math.floor(v/50+0.5)*50,450,800) then return end
            builder.breakConfirmMs=math.clamp(math.floor(v/50+0.5)*50,450,800)
            env.ChliseHubDirtConfirmMs=builder.breakConfirmMs
            print("[DIRT FARM SETTING] konfirmasi",builder.breakConfirmMs,"ms")
        end
    })
    builder.breakIntervalMs=math.clamp(tonumber(env.ChliseHubDirtBreakMs) or 180,180,600)
    builderSection:Slider({
        Title="Interval Pukul Dirt (ms)",
        Desc="Jeda antar pukulan. Nilai kecil lebih cepat. Berlaku langsung saat Dirt Farm berjalan.",
        Value={Min=180,Max=600,Default=builder.breakIntervalMs},
        Step=20,
        Callback=function(v)
            v=tonumber(v)
            if not v or v~=v then return end
            builder.breakIntervalMs=math.clamp(math.floor(v/20+0.5)*20,180,600)
            env.ChliseHubDirtBreakMs=builder.breakIntervalMs
            print("[DIRT FARM SETTING] interval pukul",builder.breakIntervalMs,"ms")
        end
    })
    builder.topFloorY=math.clamp(tonumber(env.ChliseHubDirtTopFloorY) or 2,1,world.h-2)
    builderSection:Slider({
        Title="Batas Lantai Atas (Y)",
        Desc="Rencana mencakup area atas. Diselaraskan ke pola lantai yang ada (dibulatkan ke atas). Ubah sebelum START.",
        Value={Min=1,Max=world.h-2,Default=builder.topFloorY},Step=1,
        Callback=function(v)
            v=tonumber(v)
            if not v or v~=v then return end
            builder.topFloorY=math.clamp(math.floor(v),1,world.h-2)
            env.ChliseHubDirtTopFloorY=builder.topFloorY
        end
    })
    builderSection:Paragraph({Title="Cara pakai",
        Desc="Pilih bahan di 'Farm Material' (Dirt), berdiri di baris paling atas area, lalu nyalakan Auto Dirt Farm. Selebar world: baris celah digali bersih (block + background), lantai diisi Dirt, selang-seling turun sampai bedrock. Lubang tangga bergantian di ujung lantai."})
    local function bottomPoint()
        local s=_CHLHelpers.getState()
        if not s or not s.grounded then return nil end
        local floorY=math.floor(s.y+0.01)
        if floorY<1 or floorY>=world.h-1 then return nil end
        return {world=tostring(rawget(world,"name") or ""),
            x=math.floor(s.x),y=floorY}
    end
    local function stopBuilder(reason)
        if builder.active and builder.progressSave then pcall(builder.progressSave,true) end
        builder.rev+=1
        builder.active=false
        if builder.toggle then
            builder.syncing=true
            pcall(function() builder.toggle:Set(false) end)
            builder.syncing=false
        end
        local nav=env.ChliseHubWorldBuilderNav
        if nav and type(nav.cancel)=="function" then pcall(nav.cancel) end
        print("[WORLD BUILDER]",tostring(reason),"placed",builder.placed,
            "existing",builder.existing,"deferred",builder.deferred,
            "blocked",builder.blocked)
        tell("Builder OFF | "..tostring(reason).." | placed "..
            builder.placed.." | existing "..builder.existing..
            " | deferred "..builder.deferred.." | blocked "..builder.blocked)
    end
    env.ChliseHubWorldBuilder={
        stop=stopBuilder,running=function() return builder.active end
    }
    local function builderWalkable(x,y)
        if x<0 or x>=world.w or y<1 or y>=world.h-1 then return false end
        local id=_CHLHelpers.tileAt("fg",x,y)
        local item=id and db[id]
        if type(item)=="table" and item.solid==true
            and item.platform~=true and item.kind~="seed" then return false end
        local below=db[_CHLHelpers.tileAt("fg",x,y+1) or 0]
        return type(below)=="table"
            and (below.solid==true or below.platform==true)
            and not below.deadly and not below.hurts and not below.laser
    end
    local function builderRun()
        if builder.active or active or occupied() then
            tell("Builder WAIT | matikan Auto Farm / Rotation / Drop / World Action dahulu")
            return
        end
        if not chosen or _CHLHelpers.countItem(chosen)<=0 then
            tell("Builder memerlukan material Dirt / Platform di inventory")
            return
        end
        local nav=env.ChliseHubWorldBuilderNav
        if not nav or type(nav.walk)~="function" then
            tell("Shared Safe Walk belum tersedia")
            return
        end
        local state=_CHLHelpers.getState()
        if not state or not state.grounded then
            tell("Berdiri dulu sebelum Start Builder")
            return
        end
        builder.active=true
        builder.rev+=1
        builder.placed,builder.existing,builder.deferred,builder.blocked,builder.dug=0,0,0,0,0
        local rev=builder.rev
        local originalWorld=world
        local itemId=chosen
        local isDirt=tostring(db[itemId] and db[itemId].name or ""):lower()=="dirt"
        local breakNative=isDirt and _CHLHelpers.detectNativePunch() or nil
        local remembered=builder.bottom
        local point=remembered and remembered.world==
            tostring(rawget(world,"name") or "") and remembered or bottomPoint()
        if not point then
            builder.active=false
            tell("Tidak ada bottom row: berdiri di atas lantai dasar dulu")
            return
        end
        -- GrowBlox Y grows DOWN. Start at the floor directly beneath the
        -- player (not playerY-1), then subtract gap for each higher row.
        local startX=math.clamp(point.x-2,0,world.w-1)
        local bottomY=point.y
        local lastX=math.min(world.w-1,startX+builder.width-1)
        local work={}
        print("[WORLD BUILDER BOTTOM] start",startX,bottomY,
            "| top",bottomY-(builder.rows-1)*builder.gap,
            "| anchor",remembered and "saved" or "current")
        -- Build ordered bottom-up, alternating direction to reduce travel.
        for rowIndex=0,builder.rows-1 do
            local y=bottomY-rowIndex*builder.gap
            if y>=0 and y<world.h-2 then
                local reverse=rowIndex%2==1
                for j=0,lastX-startX do
                    local x=reverse and lastX-j or startX+j
                    -- Alternate stair opening. Do not seal the only vertical
                    -- access at every completed row.
                    local stair=(rowIndex%2==0) and lastX or startX
                    if x~=stair then
                        local id=_CHLHelpers.tileAt("fg",x,y)
                        if id==itemId then
                            builder.existing+=1
                        elseif (id==0 and _CHLHelpers.canBuild(x,y))
                            or (isDirt and breakNative and type(db[id])=="table"
                                and ({dirt=true,rock=true,lava=true})[
                                    tostring(db[id].name or ""):lower()]
                                and not db[id].lock and not db[id].area
                                and not db[id].guildLock and not db[id].vend
                                and not db[id].display and not db[id].deadly
                                and not db[id].hurts and not db[id].laser) then
                            work[#work+1]={x=x,y=y}
                        else
                            builder.blocked+=1
                        end
                    end
                end
            end
        end
        print("[WORLD BUILDER SCAN] item",itemId,"bottom to top",bottomY,
            "->",bottomY-(builder.rows-1)*builder.gap,"| stair gaps alternating",
            "| terrain carve",isDirt and breakNative~=nil,"rows",builder.rows,
            "length",builder.width,"gap",builder.gap,
            "pending",#work,"existing",builder.existing,"blocked",builder.blocked)
        tell("Builder ON | pending "..#work.." | existing "..builder.existing)
        task.spawn(function()
            local ok,err=pcall(function()
              -- Pass 1 builds the queue; pass 2 retries tiles deferred in
              -- pass 1 (unreachable stand, nav or placement not confirmed).
              for pass=1,2 do
                local retry={}
                local deferredBefore=builder.deferred
                if pass==2 then
                    if #work==0 then break end
                    print("[WORLD BUILDER] retry pass | tiles",#work)
                    tell("Builder retry | "..#work.." tile tertunda")
                end
                -- `continue` skips the loop tail, so the previous tile's
                -- deferral is recorded at the start of the next iteration.
                local lastTile,lastDeferred=nil,builder.deferred
                for index,tile in ipairs(work) do
                    if lastTile and builder.deferred>lastDeferred then
                        retry[#retry+1]=lastTile
                    end
                    lastTile,lastDeferred=tile,builder.deferred
                    -- Universal Return pauses Builder without abandoning the
                    -- ordered build queue; manual Stop still cancels it.
                    while builder.active and builder.rev==rev
                        and (guardPaused or dropPause) do
                        task.wait(0.35)
                    end
                    if not builder.active or builder.rev~=rev
                        or world~=originalWorld then break end
                    if running or breakRunning or
                        (env.ChliseHubFarmRuntime and
                        env.ChliseHubFarmRuntime.running()) then
                        stopBuilder("other automation started");break
                    end
                    if _CHLHelpers.tileAt("fg",tile.x,tile.y)==itemId then
                        builder.existing+=1
                        continue
                    end
                    local current=_CHLHelpers.tileAt("fg",tile.x,tile.y)
                    local meta=db[current]
                    local carve=isDirt and breakNative and type(meta)=="table"
                        and ({dirt=true,rock=true,lava=true})[
                            tostring(meta.name or ""):lower()]
                        and not meta.lock and not meta.area and not meta.guildLock
                        and not meta.vend and not meta.display and not meta.deadly
                        and not meta.hurts and not meta.laser
                    if current~=0 and not carve then
                        builder.blocked+=1;continue
                    end
                    if current==0 and not _CHLHelpers.canBuild(tile.x,tile.y) then
                        builder.blocked+=1;continue
                    end
                    if _CHLHelpers.countItem(itemId)<=0 then
                        stopBuilder("material exhausted");break
                    end
                    local body=_CHLHelpers.getState()
                    if not body then builder.deferred+=1;continue end
                    if not _CHLHelpers.inRange(body,tile.x,tile.y) then
                        -- Prefer standing on the same row as target or one
                        -- row lower. A real support must exist at that tile.
                        local targetStand=nil
                        -- Stand anywhere within reach: on the row being
                        -- built (dy -1/0) down to the previous floor
                        -- (dy = gap-1). Only dy 0..1 used to be searched, so
                        -- with gap >= 3 upper rows found no stand at all.
                        for dy=-1,math.max(1,builder.gap-1) do
                            for dx=-2,2 do
                                local sx,sy=tile.x+dx,tile.y+dy
                                local cx,cy=(tile.x+0.5)-(sx+0.5),(tile.y+0.5)-(sy+0.5)
                                if cx*cx+cy*cy<=(MAX_RANGE-0.1)^2
                                    and builderWalkable(sx,sy)
                                    and _CHLHelpers.canBuild(sx,sy) then
                                    local delta=(sx+0.5-body.x)^2
                                        +(sy+0.5-(body.y-0.475))^2
                                    if not targetStand or delta<targetStand.d then
                                        targetStand={x=sx,y=sy,d=delta}
                                    end
                                end
                            end
                        end
                        if not targetStand then
                            builder.deferred+=1
                            if builder.deferred<=5 then
                                print("[WORLD BUILDER DEFER] no safe stand",tile.x,tile.y)
                            end
                            continue
                        end
                        local reached,reason=false,"no navigator"
                        local farmRt=env.ChliseHubFarmRuntime
                        if type(farmRt)=="table" and type(farmRt.directTest)=="function" then
                            local okD,r1,r2=pcall(farmRt.directTest,targetStand.x,targetStand.y)
                            reached,reason=okD and r1==true,okD and r2 or tostring(r1)
                        end
                        if not reached then
                            reached,reason=nav.walk(targetStand.x,targetStand.y)
                        end
                        if not builder.active or builder.rev~=rev then break end
                        if not reached then
                            builder.deferred+=1
                            if builder.deferred<=5 then
                                print("[WORLD BUILDER DEFER] nav",tile.x,tile.y,reason)
                            end
                            continue
                        end
                        body=_CHLHelpers.getState()
                    end
                    -- Carve only verified, ordinary terrain, never a lock or
                    -- a supporting tile directly under the standing player.
                    if body and carve and _CHLHelpers.inRange(body,tile.x,tile.y)
                        and not (math.floor(body.x)==tile.x
                            and math.floor(body.y+0.01)==tile.y) then
                        local hits=0
                        while builder.active and builder.rev==rev and hits<24
                            and not guardPaused and not dropPause
                            and _CHLHelpers.tileAt("fg",tile.x,tile.y)==current do
                            local okHit=pcall(breakNative,tile.x,tile.y,true,nil)
                            if not okHit then break end
                            hits+=1
                            task.wait(0.20)
                        end
                        if _CHLHelpers.tileAt("fg",tile.x,tile.y)==0 then
                            builder.dug+=1
                        end
                        body=_CHLHelpers.getState()
                    end
                    if body and _CHLHelpers.inRange(body,tile.x,tile.y)
                        and _CHLHelpers.tileAt("fg",tile.x,tile.y)==0
                        and _CHLHelpers.canBuild(tile.x,tile.y) then
                        local didPlace=false
                        for attempt=1,2 do
                            if not builder.active or builder.rev~=rev then break end
                            local placedOk,result=pcall(refs.place,"fg",
                                tile.x,tile.y,itemId,false,false)
                            if placedOk and result~=false then
                                task.wait(0.20)
                                if _CHLHelpers.tileAt("fg",tile.x,tile.y)==itemId then
                                    didPlace=true
                                    builder.placed+=1
                                    break
                                end
                            end
                            task.wait(0.20)
                        end
                        if not didPlace then builder.deferred+=1 end
                    else
                        builder.deferred+=1
                    end
                    if os.clock()-builder.progressAt>=2.5 then
                        builder.progressAt=os.clock()
                        tell("Builder "..index.."/"..#work.." | placed "..
                            builder.placed.." | existing "..builder.existing..
                            " | deferred "..builder.deferred)
                    end
                    -- No busy-loop world rescan and no WindUI update per tile.
                    task.wait(0.08)
                end
                if lastTile and builder.deferred>lastDeferred then
                    retry[#retry+1]=lastTile
                end
                if not builder.active or builder.rev~=rev then break end
                if pass==1 then
                    -- Count only final failures in the summary.
                    builder.deferred=deferredBefore
                end
                work=retry
              end
            end)
            if builder.active and builder.rev==rev then
                stopBuilder(ok and "selesai"
                    or ("error: "..tostring(err)))
            end
        end)
    end
    -- Auto Dirt Farm (reference layout): from the row the player stands in,
    -- alternate GAP rows (dug clear, fg + bg) and FLOOR rows (solid; empty
    -- tiles filled with the Farm Material) down to bedrock, full world width.
    -- Each floor has a stair hole at the far end, alternating sides.
    -- Movement follows Clear World: column by column with the shared
    -- navigator, digging/placing everything in reach before each step.
    -- Stored on `builder` (no new local in this scope).
    function builder.dirtRun()
        if builder.active or active or occupied() then
            tell("Dirt Farm WAIT | matikan Auto Farm / Rotation / Drop / World Action dahulu")
            return
        end
        if not chosen then
            tell("Pilih Farm Material dahulu")
            return
        end
        local nav=env.ChliseHubWorldBuilderNav
        if not nav or type(nav.walk)~="function" then
            tell("Navigator belum tersedia");return
        end
        local punchFn=_CHLHelpers.detectNativePunch()
        if type(punchFn)~="function" then
            tell("Native punch belum ditemukan");return
        end
        local s0=_CHLHelpers.getState()
        if not s0 or s0.dead or not s0.grounded then
            tell("Berdiri di lantai dulu");return
        end
        builder.active=true
        builder.rev+=1
        builder.progressSave=nil
        builder.placed,builder.existing,builder.deferred,builder.blocked,builder.dug=0,0,0,0,0
        local rev=builder.rev
        local itemId=chosen
        local startWorld=refs.worldKey()
        local W=world.w
        local gy=math.floor(s0.y-0.475)
        print("[DIRT FARM] START | material",itemId,"| first gap row",gy,
            "| floor",gy+1,"| width 0 ..",W-1)
        tell("Dirt Farm ON | mulai baris Y"..gy)
        task.spawn(function()
            local ok,err=pcall(function()
                local function live()
                    return builder.active and builder.rev==rev
                        and refs.worldKey()==startWorld
                end
                local function waitPause()
                    while live() and (guardPaused or dropPause) do task.wait(0.3) end
                end
                local function meta(id) return id and id~=0 and db[id] or nil end
                local function diggable(id)
                    local m=meta(id)
                    if not m or m.lock or m.area or m.guildLock or m.vend or m.display then
                        return false
                    end
                    -- World preparation is restricted to Dirt blocks, never plants.
                    -- Natural world-gen tiles only: Dirt, Rock, Lava, Cave Background.
                    local nm=tostring(m.name or ""):lower()
                    return m.kind~="seed" and (nm=="dirt" or nm=="rock" or nm=="lava"
                        or nm=="cave background")
                        and (tonumber(m.hits) or 0)>0
                end
                local function solidFloor(id)
                    local m=meta(id)
                    return m~=nil and m.solid==true and m.kind~="seed"
                        and not m.deadly and not m.hurts and not m.laser
                end
                local function here()
                    local b=_CHLHelpers.getState()
                    if not b or b.dead then return nil end
                    return math.floor(b.x),math.floor(b.y-0.475),b
                end
                local function reach(x,y)
                    local b=_CHLHelpers.getState()
                    return b~=nil and _CHLHelpers.inRange(b,x,y)
                end
                local function hit(x,y,layer)
                    local before=_CHLHelpers.tileAt(layer,x,y)
                    if not before or before==0 then return true end
                    if not diggable(before) then return false end
                    local n,changedAt=0,nil
                    local deadline=os.clock()+10
                    while live() and os.clock()<deadline do
                        waitPause()
                        if not live() then return false end
                        local current=_CHLHelpers.tileAt(layer,x,y)
                        if current~=nil and current~=before then
                            changedAt=changedAt or os.clock()
                            -- A local prediction can briefly disappear then roll back.
                            -- Hold all further hits until the change stays visible.
                            if os.clock()-changedAt>=builder.breakConfirmMs/1000 then
                                builder.dug+=1
                                return true
                            end
                            task.wait(0.05)
                        else
                            changedAt=nil
                            if n>=30 or not reach(x,y) or not diggable(current) then return false end
                            local foreground=_CHLHelpers.tileAt("fg",x,y)
                            if layer=="bg" and foreground~=0 then return false end
                            local okHit=_CHLHelpers.punchVisual(punchFn,x,y)
                            if not okHit then return false end
                            n+=1
                            task.wait(builder.breakIntervalMs/1000)
                        end
                    end
                    return false
                end
                -- Walk-through objects (Main Door, signs, ...) that cannot
                -- be punched are kept: they don't block the gap row.
                local function passable(id,x,y)
                    if x~=nil and y~=nil then return _CHLHelpers.farmPassable(x,y) end
                    if not id or id==0 then return true end
                    local m=meta(id)
                    return m~=nil and m.solid~=true
                        and not m.deadly and not m.hurts and not m.laser
                end
                builder.keptTiles={}
                local function clearGap(x,y)
                    if x<0 or x>=W then return false end
                    local id=_CHLHelpers.tileAt("fg",x,y)
                    if id and id~=0 then
                        if not diggable(id) then
                            if passable(id,x,y) then
                                local key=x..","..y
                                if not builder.keptTiles[key] then
                                    builder.keptTiles[key]=true
                                    print("[DIRT FARM] keep walk-through",x,y,
                                        "|",tostring(meta(id) and meta(id).name or id))
                                end
                                return true
                            end
                            builder.blocked+=1
                            return false
                        end
                        if not hit(x,y,"fg") then return false end
                    end
                    local bg=_CHLHelpers.tileAt("bg",x,y)
                    if bg and bg~=0 and diggable(bg) and not hit(x,y,"bg") then return false end
                    return passable(_CHLHelpers.tileAt("fg",x,y),x,y)
                end

                local function clearUpper(x,y)
                    local id=_CHLHelpers.tileAt("fg",x,y)
                    if id and id~=0 and not diggable(id) then
                        local key="upper:"..x..","..y
                        if not builder.keptTiles[key] then
                            builder.keptTiles[key]=true
                            print("[DIRT FARM] keep protected upper",x,y,"|",tostring(meta(id) and meta(id).name or id))
                        end
                        return true
                    end
                    return clearGap(x,y)
                end

                builder.ensureMaterial=function(floorY,force)
                    if not force and _CHLHelpers.countItem(itemId)>0 and not (builder.progress and builder.progress.production) then return true end
                    if force and _CHLHelpers.countItem(itemId)>=200 then
                        return false,"Place gagal tetapi inventory terbaca penuh; perlu verifikasi stok material"
                    end
                    local farm=env.ChliseHubFarmRuntime
                    if not farm or type(farm.produceMaterial)~="function" then
                        return false,"Mesin produksi material belum tersedia"
                    end
                    local function baseName(item)
                        return tostring(item and item.name or ""):lower()
                            :gsub("%s+seeds?$",""):gsub("%s+blocks?$",""):gsub("[^%w]","")
                    end
                    local seed=itemId+1
                    if not db[seed] or db[seed].kind~="seed"
                        or baseName(db[seed])~=baseName(db[itemId]) then
                        return false,"Seed pasangan material belum ditemukan"
                    end
                    local record=builder.progress and builder.progress.production
                    if not record then
                        local x,y=here()
                        if not x then return false,"Posisi produksi tidak tersedia" end
                        local needed=1
                        if builder.dirtRows then
                            needed=0
                            for _,fy in ipairs(builder.dirtRows) do
                                for cx=0,W-1 do
                                    if not (builder.dirtHole and builder.dirtHole(cx,fy))
                                        and not solidFloor(_CHLHelpers.tileAt("fg",cx,fy)) then needed+=1 end
                                end
                            end
                        end
                        record={home={x=x,y=y},floorY=floorY,row=builder.progress and builder.progress.materialRow,
                            cycle=builder.progress and builder.progress.materialCycle,
                            target=math.clamp(needed+(force and _CHLHelpers.countItem(itemId) or 0),1,200)}
                        if not builder.progress then
                            builder.progress={version=2,world=tostring(startWorld),w=W,h=world.h,
                                material=itemId,top=builder.dirtTop,stairPhase=builder.dirtPhase,buildStyle="ceiling-1",
                                row=(y-builder.dirtTop)/2,left=x<=W-1-x,phase="down",entered=false}
                            env.ChliseHubDirtProgress[startWorld]=builder.progress
                        end
                        builder.progress.production=record
                    end
                    local function saveProduction()
                        if builder.progressSave then
                            builder.progressSave(true)
                        elseif builder.saveTemplate and builder.template then
                            builder.template.progress=builder.progress
                            builder.saveTemplate(builder.progress.left)
                        end
                    end
                    saveProduction()
                    tell("Dirt Farm PRODUKSI | lantai Y"..record.floorY..
                        " | mesin rotasi: Plant / Harvest / Collect / PNB")
                    local untilFree=os.clock()+2
                    while env.ChliseHubDirtProduction and not env.ChliseHubDirtProduction.live()
                        and live() and os.clock()<untilFree do task.wait(0.05) end
                    if not live() then return false,"stopped" end
                    local success,why=farm.produceMaterial({
                        material=itemId,seedId=seed,target=record.target,row=record.row,cycle=record.cycle,force=force,
                        setCycle=function(cycle,force)
                            record.cycle=cycle
                            if force then saveProduction() elseif builder.progressSave then builder.progressSave(false) end
                        end,
                        punch=punchFn,live=live,wait=waitPause,status=tell,
                        setRow=function(y)
                            record.row=y
                            saveProduction()
                        end})
                    if not success then return false,why end
                    waitPause()
                    if not live() then return false,"stopped" end
                    local returned,reason=nav.walk(record.home.x,record.home.y,true)
                    if not returned then return false,"Produksi selesai; belum kembali: "..tostring(reason) end
                    if builder.progress then
                        builder.progress.materialRow=record.row
                        builder.progress.materialCycle=record.cycle
                        builder.progress.production=nil
                    end
                    saveProduction()
                    tell("Dirt Farm LANJUT PASANG | Y"..record.floorY..
                        " | stock ".._CHLHelpers.countItem(itemId))
                    return _CHLHelpers.countItem(itemId)>0,"Produksi belum menambah block"
                end
                local function makeFloor(x,y,allowProduction)
                    if x<0 or x>=W then return false end
                    if builder.dirtHole and builder.dirtHole(x,y) then
                        return false,"lubang tangga dipertahankan"
                    end
                    local id=_CHLHelpers.tileAt("fg",x,y)
                    if id==nil then return false end
                    if id~=0 and solidFloor(id) then return true end
                    if id~=0 then
                        if not diggable(id) then builder.blocked+=1;return false end
                        hit(x,y,"fg")
                        if (_CHLHelpers.tileAt("fg",x,y) or 0)~=0 then return false end
                    end
                    if not _CHLHelpers.canBuild(x,y) then builder.blocked+=1;return false end
                    if _CHLHelpers.countItem(itemId)<=0 then
                        if allowProduction==false then return false,"empty" end
                        local stocked,why=builder.ensureMaterial(y)
                        if not stocked then return false,why end
                        if not live() then return false,"stopped" end
                        id=_CHLHelpers.tileAt("fg",x,y)
                        if id~=0 then return solidFloor(id),"Tile target berubah saat produksi" end
                        if not _CHLHelpers.canBuild(x,y) then return false,"Tile tidak dapat dipasang setelah produksi" end
                    end
                    for supplyAttempt=1,(allowProduction==false and 1 or 2) do
                            for attempt=1,(allowProduction==false and 1 or 3) do
                            if not live() then return false end
                            local before=_CHLHelpers.countItem(itemId)
                            pcall(refs.place,"fg",x,y,itemId,false,false)
                            task.wait(0.22)
                            if _CHLHelpers.tileAt("fg",x,y)==itemId then
                                -- Native place may update FG without consuming the bag.
                                -- Debit once for this confirmed placement only.
                                if _CHLHelpers.countItem(itemId)==before then
                                    local bag=_CHLHelpers.getGameInventory()
                                    if not bag or type(bag.remove)~="function" then
                                        return false,"Inventory material tidak dapat disinkronkan"
                                    end
                                    local removed=pcall(function() bag:remove(itemId,1) end)
                                    if not removed then return false,"Pengurangan material gagal" end
                                    _CHLHelpers.refreshInventoryGui(bag)
                                end
                                builder.placed+=1
                                return true
                            end
                    end
                        if allowProduction~=false and supplyAttempt==1 then
                            if not reach(x,y) then return false,"Target place di luar jangkauan" end
                            _CHLHelpers.getGameInventory(true)
                            print("[DIRT FARM] PLACE UNCONFIRMED | X",x,"Y",y,
                                "| stock hint",_CHLHelpers.countItem(itemId),"| refresh + production retry")
                            local current=_CHLHelpers.tileAt("fg",x,y)
                            if current~=0 then return solidFloor(current),"Tile target berubah" end
                            if not _CHLHelpers.canBuild(x,y) then return false,"Tile tidak dapat dipasang" end
                            -- A delayed/rejected place is not evidence of empty stock.
                            -- Only enter production after refreshed stock is actually zero.
                            if _CHLHelpers.countItem(itemId)<=0 then
                                local supplied,why=builder.ensureMaterial(y)
                                if not supplied then return false,why end
                            end
                            if not live() then return false,"stopped" end
                            local current=_CHLHelpers.tileAt("fg",x,y)
                            if current~=0 then return solidFloor(current),"Tile berubah saat produksi" end
                            if not _CHLHelpers.canBuild(x,y) then return false,"Tile tidak dapat dipasang setelah produksi" end
                        end
                    end
                    builder.deferred+=1
                    return false,"place-unconfirmed"
                end
                local function isLava(id)
                    local m=meta(id)
                    return m~=nil and tostring(m.name or ""):lower()=="lava"
                end
                -- Lava first (like Clear World): break every Lava tile in
                -- reach around the player before any dig/place/step.
                -- Returns true when Lava still remains in reach.
                local function lavaFirst()
                    local px,py=here()
                    if not px then return false end
                    local left=false
                    for dy=-1,2 do
                        for dx=-2,2 do
                            local x,y=px+dx,py+dy
                            if x>=0 and x<W and y>=0 and y<world.h
                                and isLava(_CHLHelpers.tileAt("fg",x,y)) then
                                if reach(x,y) and diggable(_CHLHelpers.tileAt("fg",x,y)) then
                                    print("[DIRT FARM LAVA] break",x,y)
                                    hit(x,y,"fg")
                                    -- broken Lava in a floor row leaves a hole:
                                    -- close it with Dirt (not a stair hole)
                                    local g0=builder.dirtTop
                                    if g0 and y>g0 and (y-g0)%2==1
                                        and not (builder.dirtHole and builder.dirtHole(x,y))
                                        and (_CHLHelpers.tileAt("fg",x,y) or 0)==0 then
                                        print("[DIRT FARM LAVA] refill floor",x,y)
                                        makeFloor(x,y)
                                    end
                                end
                                if isLava(_CHLHelpers.tileAt("fg",x,y)) then left=true end
                            end
                        end
                    end
                    return left
                end
                -- Never step into a column with Lava in the body, ceiling or
                -- floor tile.
                local function lavaAt(x,y)
                    return isLava(_CHLHelpers.tileAt("fg",x,y)) or isLava(_CHLHelpers.tileAt("fg",x,y-1))
                        or isLava(_CHLHelpers.tileAt("fg",x,y+1))
                end
                local function hardRow(y)
                    if y>=world.h-1 then return true end
                    local hard=0
                    for x=0,W-1 do
                        local id=_CHLHelpers.tileAt("fg",x,y)
                        if id and id~=0 and solidFloor(id) and not diggable(id) then
                            hard+=1
                        end
                    end
                    return hard*2>W
                end
                local function walk(x,y)
                    waitPause()
                    -- Tiles changed since the last move -> fresh nav map.
                    local fresh=builder.dug+builder.placed~=(builder.navMark or -1)
                    builder.navMark=builder.dug+builder.placed
                    local okW,reached,why=pcall(nav.walk,x,y,fresh)
                    local px,py=here()
                    if px~=x or py~=y then
                        local function nm(id)
                            if id==nil then return "nil" end
                            if id==0 then return "0" end
                            local m=meta(id)
                            return tostring(m and m.name or id)..
                                (m and (" s="..tostring(m.solid).." k="..tostring(m.kind)) or "")
                        end
                        print("[DIRT FARM WALK FAIL]",px,py,"->",x,y,"| ok",okW,
                            "| reached",tostring(reached),"| why",tostring(why),
                            "| fresh",fresh,
                            "| head",nm(_CHLHelpers.tileAt("fg",x,y-1)),
                            "| body",nm(_CHLHelpers.tileAt("fg",x,y)),"bg",nm(_CHLHelpers.tileAt("bg",x,y)),
                            "| floor",nm(_CHLHelpers.tileAt("fg",x,y+1)))
                    end
                    return px==x and py==y, okW and why or tostring(reached)
                end
                -- Sweep the gap row `y` up to column `toX` (inclusive):
                -- prepare 0..1 columns ahead (gap clear + floor solid), step.
                -- Stair holes (n4th landCols pattern, row k from the top):
                -- even k -> columns 0 and W-1 open; odd k -> 1 and W-2 open.
                local gy0=nil
                local function stairHole(x,fy)
                    if not gy0 then return false end
                    local k=(fy-1-gy0)/2
                    if k<0 or k%1~=0 then return false end
                    if (k+(builder.dirtPhase or 0))%2==0 then return x==0 or x==W-1 end
                    return x==1 or x==W-2
                end
                -- mode "dig": clear the gap row; place a floor ONLY as a
                -- bridge where the next step has no floor.
                -- mode "place": fill every missing floor (not stair holes).
                builder.dirtHole=stairHole
                local function continuousPlace(y,toX)
                    local phys=env.ChliseHubDirectPhysics
                    if type(phys)~="table" or env.ChliseHubVelocityBuilder==false then return false end
                    local px=here()
                    if not px then return false end
                    local d=(toX>px and 1) or (toX<px and -1) or 0
                    if d==0 then
                        -- Already in the end column: settle on its center so
                        -- edge work (stair/edge floors) stays in reach.
                        local RS=game:GetService("RunService")
                        local t0,dt=os.clock(),1/60
                        while live() and os.clock()-t0<1.5 do
                            local qs=_CHLHelpers.getState()
                            if not qs or qs.dead then break end
                            local want=toX+0.5-qs.x
                            if math.abs(want)<0.06 then break end
                            phys.vx=math.sign(want)*math.min(4.5,math.abs(want)/math.max(1/120,dt))
                            dt=RS.Heartbeat:Wait()
                        end
                        phys.vx=0
                        return false
                    end
                    for cx=px,toX,d do
                        local why=lavaAt(cx,y) and "lava"
                            or (not passable(_CHLHelpers.tileAt("fg",cx,y),cx,y) and "jalur tertutup")
                            or (not solidFloor(_CHLHelpers.tileAt("fg",cx,y+1)) and "pijakan kosong")
                        if not why and builder.triple and builder.triple.up then
                            local uf,ub=_CHLHelpers.tileAt("fg",cx,y-2),_CHLHelpers.tileAt("bg",cx,y-2)
                            if uf==nil or ub==nil or (uf~=0 and diggable(uf)) or (ub~=0 and diggable(ub)) then
                                why="atas belum bersih"
                            end
                        end
                        if why then
                            print("[DIRT FARM] PLACE WALK SKIP | Y"..(y-1).." | X"..cx.." "..why)
                            return false
                        end
                    end
                    local function need(cx)
                        return not stairHole(cx,y-1) and not solidFloor(_CHLHelpers.tileAt("fg",cx,y-1))
                    end
                    local speed=tonumber(env.ChliseHubDirtPlaceWalkSpeed) or 4.5
                    local frontier=px
                    local moving=true
                    local RS=game:GetService("RunService")
                    task.spawn(function()
                        local dt=1/60
                        while moving and live() do
                            local s=_CHLHelpers.getState()
                            if not s or s.dead then break end
                            local limit=frontier+d
                            local goal=d>0 and math.min(toX,limit) or math.max(toX,limit)
                            local want=goal+0.5-s.x
                            if math.abs(want)<0.06 then phys.vx=0
                            else phys.vx=math.sign(want)*math.min(speed,math.abs(want)/math.max(1/120,dt)) end
                            dt=RS.Heartbeat:Wait()
                        end
                        phys.vx=0
                    end)
                    local tries,lastCol,started=0,nil,os.clock()
                    local progressAt=os.clock()
                    local result,reason=false,nil
                    while live() do
                        waitPause()
                        while (toX-frontier)*d>=0 and not need(frontier) do
                            frontier+=d;progressAt=os.clock()
                        end
                        if (toX-frontier)*d<0 then
                            local qx,qy,qs=here()
                            if qx==toX and qy==y and qs and math.abs(qs.x-(toX+0.5))<0.12
                                and math.abs(qs.vx or 0)<0.5 then result=true;break end
                            if os.clock()-progressAt>3 then break end
                            task.wait(0.03)
                        elseif reach(frontier,y-1) then
                            if lastCol~=frontier then lastCol=frontier;tries=0 end
                            tries+=1
                            if tries>4 then break end
                            local placed,why=makeFloor(frontier,y-1,false)
                            if not placed and why=="empty" then reason="empty";break end
                            if placed then progressAt=os.clock() end
                        else
                            if os.clock()-progressAt>3 then break end
                            task.wait(0.03)
                        end
                    end
                    moving=false
                    phys.vx=0
                    print(string.format("[DIRT FARM] PLACE WALK | Y%d -> X%d | %s | %.1fs | speed %.1f",
                        y-1,toX,result and "OK" or ("fallback at X"..tostring(frontier)),os.clock()-started,speed))
                    return result,reason
                end
                local function sweep(y,toX,mode)
                    mode=mode or "dig"
                    local fy=y+1
                    local fails=0
                    local placeWalk=mode=="triple" and builder.triple and builder.triple.place
                    local cpEmpty=false
                    if placeWalk then
                        local _,r=continuousPlace(y,toX)
                        cpEmpty=r=="empty"
                    end
                    while live() do
                        waitPause()
                        if placeWalk and cpEmpty and _CHLHelpers.countItem(itemId)>0 then
                            local _,r=continuousPlace(y,toX)
                            cpEmpty=r=="empty"
                        end
                        local px,py=here()
                        if not px then return false,"karakter tidak tersedia" end
                        if py~=y then
                            -- Let a jump/fall settle before diagnosing a wrong row.
                            local settleUntil=os.clock()+0.65
                            repeat
                                if not live() then return false,"stopped" end
                                task.wait(0.05)
                                px,py=here()
                            until py==y or os.clock()>=settleUntil
                            if py~=y then
                                -- Recover only to a verified safe tile on this row.
                                local recovered=px and math.abs((py or y+3)-y)<=2
                                    and passable(_CHLHelpers.tileAt("fg",px,y),px,y)
                                    and solidFloor(_CHLHelpers.tileAt("fg",px,y+1))
                                    and walk(px,y)
                                px,py=here()
                                if not recovered or py~=y then
                                    return false,"keluar dari baris Y"..y.." (sekarang Y"..tostring(py)..")"
                                end
                            end
                        end
                        local d=(toX>px and 1) or (toX<px and -1) or 0
                        if builder.progress then
                            builder.progress.targetX=toX
                            if builder.progressSave then builder.progressSave(false) end
                        end
                        lavaFirst()
                        local tr=mode=="triple" and builder.triple
                        if tr then
                            -- Retry the upper tile from directly underneath it.
                            -- A diagonal upper target may leave reach while walking.
                            if tr.place and not stairHole(px,y-1) then
                                local built,why=makeFloor(px,y-1)
                                if not built then return false,why or "lantai atas belum terpasang" end
                            end
                            if tr.up then
                                local key=px..":"..(y-2)
                                if not clearUpper(px,y-2) then
                                    if not walk(px,y) or not clearUpper(px,y-2) then
                                        return false,"tile atas belum selesai X"..px.." Y"..(y-2)
                                    end
                                end
                                if builder.pendingUpper then builder.pendingUpper[key]=nil end
                            end
                            -- Collect every tile to dig in reach (Y and Y-2,
                            -- 1 column ahead) and punch them ALTERNATELY:
                            -- one hit each per round until all are gone.
                            local list={}
                            for k=1,1 do
                                local tx=px+d*k
                                if tx<0 or tx>=W or (d~=0 and (tx-toX)*d>0) then break end
                                for _,ry in ipairs(tr.up and {y,y-2} or {y}) do
                                    if not (k==0 and ry==y) and (reach(tx,ry) or (tr.up and ry==y-2)) then
                                        local f,b=_CHLHelpers.tileAt("fg",tx,ry),_CHLHelpers.tileAt("bg",tx,ry)
                                        if (f==0 or diggable(f)) and ((f and f~=0 and diggable(f) and not passable(f,tx,ry))
                                            or (b and b~=0 and diggable(b))) then
                                            list[#list+1]={x=tx,y=ry}
                                        end
                                    end
                                end
                                if d==0 then break end
                            end
                            local function done(t)
                                local f,b=_CHLHelpers.tileAt("fg",t.x,t.y),_CHLHelpers.tileAt("bg",t.x,t.y)
                                local fOk=f~=nil and (f==0 or passable(f,t.x,t.y) or not diggable(f))
                                local bOk=b~=nil and (b==0 or not diggable(b))
                                return fOk and bOk
                            end
                            for _=1,40 do
                                if not live() then break end
                                waitPause()
                                local any=false
                                for _,t in ipairs(list) do
                                    local cleared=done(t)
                                    if not cleared then
                                        t.ok=false
                                        t.clearAt=nil
                                    end
                                    if not t.ok then
                                        if cleared then
                                            t.clearAt=t.clearAt or os.clock()
                                            if os.clock()-t.clearAt>=builder.breakConfirmMs/1000 then
                                                t.ok=true
                                                builder.dug+=1
                                            else
                                                any=true
                                            end
                                        elseif reach(t.x,t.y) then
                                            local current=_CHLHelpers.tileAt("fg",t.x,t.y)
                                            if current~=0 and not diggable(current) then
                                                return false,"Tile berubah; tanaman/block lain dipertahankan"
                                            end
                                            any=true
                                            _CHLHelpers.punchVisual(punchFn,t.x,t.y)
                                            task.wait(builder.breakIntervalMs/1000)
                                        end
                                    end
                                end
                                if not any then break end
                                task.wait(0.05)
                            end
                            -- Never move/place on an unconfirmed batch.
                            for _,t in ipairs(list) do
                                if not t.ok or not done(t) then
                                    if tr.up and t.y==y-2 then
                                        builder.pendingUpper=builder.pendingUpper or {}
                                        builder.pendingUpper[t.x..":"..t.y]={x=t.x,y=t.y}
                                    else
                                        return false,"tile depan belum stabil X"..t.x.." Y"..t.y
                                    end
                                elseif builder.pendingUpper then
                                    builder.pendingUpper[t.x..":"..t.y]=nil
                                end
                            end
                            -- floors: close the floor BELOW (no stair hole is
                            -- needed under a finished row); keep the climb
                            -- hole in the floor above.
                            for k=1,1 do
                                local tx=px+d*k
                                if tx<0 or tx>=W or (d~=0 and (tx-toX)*d>0) then break end
                                local buildY=tr.place and y-1 or fy
                                if not stairHole(tx,buildY) and reach(tx,buildY) then
                                    local fixed,w=makeFloor(tx,buildY)
                                    if not fixed then return false,w or ("lantai belum siap X"..tx.." Y"..buildY) end
                                end
                                if d==0 then break end
                            end
                        end
                        for k=0,1 do
                            if tr then break end
                            local tx=px+d*k
                            if tx<0 or tx>=W or (d~=0 and (tx-toX)*d>0) then break end
                            if k>0 and reach(tx,y) then clearGap(tx,y) end
                            local wantFloor
                            if mode=="place" or mode=="triple" then
                                wantFloor=not stairHole(tx,fy)
                            else
                                wantFloor=k==1 and not solidFloor(_CHLHelpers.tileAt("fg",tx,fy))
                            end
                            if wantFloor and reach(tx,fy) then
                                local _,why=makeFloor(tx,fy)
                                if why=="empty" then return false,"empty" end
                            end
                            if d==0 then break end
                        end
                        if d==0 then return true end
                        local nx=px+d
                        if lavaAt(nx,y) then
                            print("[DIRT FARM] lava next to path X",nx,"Y",y)
                            -- Lava next to the path is out of reach or not
                            -- broken yet: wait/retry, do not walk into it.
                            fails+=1
                            task.wait(0.2)
                        elseif passable(_CHLHelpers.tileAt("fg",nx,y),nx,y)
                            and solidFloor(_CHLHelpers.tileAt("fg",nx,fy)) then
                            -- Columns that need no work are crossed in ONE
                            -- move to the next unfinished tile, instead of a call per
                            -- column: no stop-go on prepared/natural floor.
                            local function ready(cx)
                                if cx<0 or cx>=W or lavaAt(cx,y) then return false end
                                if not passable(_CHLHelpers.tileAt("fg",cx,y),cx,y) then return false end
                                if not solidFloor(_CHLHelpers.tileAt("fg",cx,fy)) then return false end
                                if tr and tr.place and not stairHole(cx,y-1)
                                    and not solidFloor(_CHLHelpers.tileAt("fg",cx,y-1)) then return false end
                                if tr and tr.up then
                                    local upper=_CHLHelpers.tileAt("fg",cx,y-2)
                                    local upperBg=_CHLHelpers.tileAt("bg",cx,y-2)
                                    if upper==nil or not passable(upper,cx,y-2) or upperBg==nil
                                        or (upperBg~=0 and diggable(upperBg)) then return false end
                                end
                                local bg=_CHLHelpers.tileAt("bg",cx,y)
                                return bg~=nil and (bg==0 or not diggable(bg))
                            end
                            local target=nx
                            -- Single-row passes can cross an entire prepared run.
                            if ready(nx) and (not tr or not tr.down) then
                                for step=2,math.abs(toX-px) do
                                    local cx=px+d*step
                                    if (cx-toX)*d>0 or not ready(cx) then break end
                                    -- keep 1 column of look-ahead work in reach:
                                    -- stop before an unprepared column
                                    if not ready(cx+d) and (cx+d-toX)*d<=0 then
                                        target=cx;break
                                    end
                                    target=cx
                                end
                            end
                            local reached
                            local farm=env.ChliseHubFarmRuntime
                            if tr and tr.place and farm and farm.withBuildSpeed then
                                reached=farm.withBuildSpeed(function(setSlow)
                                    local velocityOn=type(env.ChliseHubDirectPhysics)=="table"
                                        and env.ChliseHubVelocityTouch~=false
                                    setSlow(not velocityOn and not ready(target+d))
                                    return walk(target,y)
                                end)
                            else
                                reached=walk(target,y)
                            end
                            if not reached then
                                local qx,qy=here()
                                reached=qy==y and qx~=px
                            end
                            if reached then fails=0 else fails+=1 end
                        else
                            fails+=1
                            task.wait(0.15)
                        end
                        if fails>=8 then
                            local gapId,floorId=_CHLHelpers.tileAt("fg",nx,y),_CHLHelpers.tileAt("fg",nx,fy)
                            local function nm(id)
                                return id==0 and "kosong" or tostring(meta(id) and meta(id).name or id)
                            end
                            return false,"tertahan di X"..nx.." Y"..y..
                                " | celah: "..nm(gapId).." | lantai: "..nm(floorId)
                        end
                        if os.clock()-builder.progressAt>=2.5 then
                            builder.progressAt=os.clock()
                            tell("Dirt Farm Y"..y.." X"..px.." | placed "..builder.placed..
                                " | dug "..builder.dug.." | Dirt ".._CHLHelpers.countItem(itemId))
                        end
                    end
                    return false,"berhenti"
                end
                local function finish(msg)
                    if not live() then return end
                    print("[DIRT FARM]",msg,"| placed",builder.placed,"dug",builder.dug,
                        "blocked",builder.blocked,"deferred",builder.deferred)
                    stopBuilder(msg)
                end
                -- Plan (like the references): floor rows every 2 tiles from
                -- the start row down to bedrock; dig ALL first, then place
                -- the missing floors from the BOTTOM row up.
                -- Resume: the top row + side of a farm started earlier in this
                -- world are remembered; starting lower inside it continues
                -- that farm instead of making a new, smaller one.
                local tops=env.ChliseHubDirtTop or {}
                env.ChliseHubDirtTop=tops
                -- Load the compact geometry template for this world.
                builder.templateFile="ChliseHub/dirt_template_"..
                    tostring(startWorld):gsub(".",function(c) return string.format("%02x",string.byte(c)) end)..".json"
                builder.savedTemplate=nil
                if type(readfile)=="function" and type(isfile)=="function" then
                    local ok,data=pcall(function()
                        if not isfile(builder.templateFile) then return nil end
                        return game:GetService("HttpService"):JSONDecode(readfile(builder.templateFile))
                    end)
                    if ok and type(data)=="table" and data.schema==1
                        and data.world==tostring(startWorld) and data.w==W and data.h==world.h
                        and type(data.topGap)=="number" and data.topGap>=0 and data.topGap<world.h-1
                        and type(data.phase)=="number" and type(data.left)=="boolean" then
                        builder.savedTemplate=data
                        if not tops[startWorld] then
                            tops[startWorld]={y=data.topGap,left=data.left,phase=data.phase}
                        end
                    end
                end
                env.ChliseHubDirtProgress=env.ChliseHubDirtProgress or {}
                builder.progress=env.ChliseHubDirtProgress[startWorld]
                    or (builder.savedTemplate and builder.savedTemplate.progress)
                if type(builder.progress)=="table" and builder.progress.version==1 then
                    builder.progress.version=2
                    if builder.progress.phase=="sweep" then
                        builder.progress.phase="down"
                        builder.progress.entered=false
                        builder.progress.left=(math.floor(s0.x)<=W-1-math.floor(s0.x))
                        builder.progress.targetX=nil
                        print("[DIRT FARM] MIGRATE | old sweep -> descend to bottom first")
                    end
                end
                if type(builder.progress)~="table" or builder.progress.version~=2
                    or builder.progress.material~=itemId or builder.progress.world~=tostring(startWorld)
                    or builder.progress.w~=W or builder.progress.h~=world.h
                    or type(builder.progress.row)~="number" or builder.progress.row%1~=0
                    or type(builder.progress.top)~="number" or builder.progress.top%1~=0
                    or builder.progress.row<0 or builder.progress.top<0
                    or builder.progress.top+builder.progress.row*2>=world.h-1
                    or (builder.progress.stairPhase~=0 and builder.progress.stairPhase~=1)
                    or type(builder.progress.left)~="boolean"
                    or not ({down=true,place=true,climb=true,paircheck=true})[builder.progress.phase] then
                    builder.progress=nil
                end
                if builder.progress then
                    local p=builder.progress
                    if p.buildStyle~="ceiling-1" then
                        p.buildStyle="ceiling-1"
                        p.entered=false
                        p.targetX=nil
                    end
                    p.paired=p.paired==true
                    local production=p.production
                    if production and _CHLHelpers.countItem(itemId)>0
                        and not (production.cycle and production.cycle.phase=="pnb") then
                        p.materialCycle=production.cycle
                        p.materialRow=production.row
                        p.production=nil
                        print("[DIRT FARM RESUME] material tersedia; lanjut pekerjaan sebelum produksi")
                    end
                    -- Existing paircheck progress still needs its live tile audit.
                    -- Older saves have no verified pair marker and safely rework once.
                    if p.production and p.phase=="place" then
                        p.production.floorY=p.top+p.row*2-1
                    end
                    local expected=p.top+p.row*2
                    local actual=math.floor(s0.y-0.475)
                    local transitional=(p.phase=="down" and (actual==expected+1 or actual==expected+2))
                        or (p.phase=="climb" and (actual==expected-1 or actual==expected-2))
                    local displacedX=p.phase=="place" and p.entered and type(p.x)=="number"
                        and math.abs(math.floor(s0.x)-p.x)>1
                    if (actual~=expected or displacedX) and not transitional and not p.production then
                        -- Position drift must not rewrite the saved work phase or row.
                        -- Return using existing floors only; never place Dirt to recover.
                        local options={}
                        local origin=tonumber(p.x) or math.floor(s0.x)
                        for x=0,W-1 do
                            if passable(_CHLHelpers.tileAt("fg",x,expected),x,expected)
                                and solidFloor(_CHLHelpers.tileAt("fg",x,expected+1))
                                and not lavaAt(x,expected) then
                                options[#options+1]=x
                            end
                        end
                        table.sort(options,function(a,b) return math.abs(a-origin)<math.abs(b-origin) end)
                        if #options==0 then
                            print("[DIRT FARM RESUME] progres lama basi: baris Y"..expected..
                                " tidak punya lantai/celah lagi | mulai baru dari posisi sekarang")
                            env.ChliseHubDirtProgress=env.ChliseHubDirtProgress or {}
                            env.ChliseHubDirtProgress[startWorld]=nil
                            if builder.savedTemplate then builder.savedTemplate.progress=nil end
                            builder.progress=nil
                            tops[startWorld]=nil
                        end
                        local returned=#options==0
                        for i=1,math.min(4,#options) do
                            if not live() then return end
                            local x=options[i]
                            if walk(x,expected) then
                                local _,y=here()
                                if y==expected then returned=true;break end
                            end
                        end
                        if not live() then return end
                        if not returned then
                            finish("Resume tertunda: kembali ke baris Y"..expected..
                                " | fase "..p.phase.." dan target lama dipertahankan")
                            return
                        end
                        if builder.progress then print("[DIRT FARM RESUME RETURN] saved row Y",expected,
                            "| phase",p.phase,"| target",p.targetX) end
                    end
                    if builder.progress then
                    gy=builder.progress.top+builder.progress.row*2
                    tops[startWorld]={y=builder.progress.top,left=builder.progress.left,phase=builder.progress.stairPhase}
                    print("[DIRT FARM RESUME]",builder.progress.phase,"| row",builder.progress.row,
                        "| direction",builder.progress.left and "RIGHT" or "LEFT",
                        "| target",builder.progress.targetX)
                    end
                end
                local saved=tops[startWorld]
                local startIdx,savedLeft=0,nil
                gy0=gy
                builder.dirtTop=nil
                if type(saved)=="table" and saved.y and saved.y<=gy and (gy-saved.y)%2==0 then
                    gy0=saved.y
                    startIdx=(gy-saved.y)/2
                    savedLeft=saved.left
                    print("[DIRT FARM] RESUME | farm top Y",gy0,"| now row",startIdx,
                        "| side",savedLeft and "LEFT" or "RIGHT")
                end
                -- Extend upward while preserving the existing two-tile grid.
                builder.dirtPhase=type(saved)=="table" and (tonumber(saved.phase) or 0) or 0
                local requestedGap=math.min(gy0,math.max(0,builder.topFloorY-1))
                -- v1.0.149: round UP (toward the sky), not down. Slider Y2 on an
                -- odd floor pattern gave top floor Y3 -> one row missing at the
                -- top. Now it becomes Y1 (gap Y0) when that row exists.
                if (gy0-requestedGap)%2~=0 then
                    if requestedGap>0 then requestedGap-=1 else requestedGap+=1 end
                end
                builder.dirtPhase=(builder.dirtPhase+(gy0-requestedGap)/2)%2
                gy0=requestedGap
                startIdx=(gy-gy0)/2
                if builder.progress and (builder.progress.top~=gy0
                    or builder.progress.stairPhase~=builder.dirtPhase) then
                    finish("batas template berubah; kembalikan pengaturan untuk melanjutkan")
                    return
                end
                builder.dirtTop=gy0
                print("[DIRT FARM] FULL HEIGHT | top floor",gy0+1,
                    "| current gap",gy,"| stair phase",builder.dirtPhase)
                do
                    local rows,need={},0
                    local y=gy0+1
                    while y<world.h-1 do
                        -- Check the walking gap BEFORE accepting its floor.
                        -- A hard floor itself is retained as the final row.
                        if hardRow(y-1) then
                            print("[DIRT FARM] PLAN BOTTOM | blocked gap Y",y-1,
                                "| last floor",rows[#rows])
                            break
                        end
                        rows[#rows+1]=y
                        for x=0,W-1 do
                            if not stairHole(x,y) and not solidFloor(_CHLHelpers.tileAt("fg",x,y)) then
                                need+=1
                            end
                        end
                        if hardRow(y) or y+2>=world.h-1 then break end
                        y+=2
                    end
                    -- Reuse the saved geometry only when its bounds/phase match.
                    local template=builder.savedTemplate
                    if template and template.topGap==gy0 and template.phase==builder.dirtPhase
                        and type(template.floors)=="table" and #template.floors>0 then
                        local valid=true
                        for j,fy in ipairs(template.floors) do
                            if type(fy)~="number" or fy%1~=0 or fy<1 or fy>=world.h-1
                                or fy~=gy0+1+(j-1)*2 then valid=false;break end
                        end
                        if valid then
                            rows=template.floors
                            need=0
                            for _,fy in ipairs(rows) do
                                for x=0,W-1 do
                                    if not stairHole(x,fy) and not solidFloor(_CHLHelpers.tileAt("fg",x,fy)) then need+=1 end
                                end
                            end
                            print("[DIRT TEMPLATE] LOADED | floors",#rows)
                        end
                    end
                    builder.dirtNeed=need
                    builder.dirtRows=rows
                    if #rows==0 or startIdx>=#rows then
                        finish("tidak ada baris aman di atas batas bawah")
                        return
                    end
                    print("[DIRT FARM] PLAN | floors",#rows,"| Y",rows[1],"..",rows[#rows],
                        "| Dirt needed ~",need,"| have",_CHLHelpers.countItem(itemId))
                    tell("Dirt Farm: "..#rows.." lantai | butuh ~"..need..
                        " Dirt | punya ".._CHLHelpers.countItem(itemId))
                end
                -- The template describes every floor, walking gap and stair hole.
                -- Existing safe solid floors are accepted; material is used for repairs.
                builder.template={schema=1,world=tostring(startWorld),w=W,h=world.h,
                    topGap=gy0,phase=builder.dirtPhase,left=savedLeft,
                    floors=builder.dirtRows,material=itemId}
                builder.auditTemplate=function(floorY)
                    local missing,blocked=0,0
                    for _,fy in ipairs(builder.dirtRows) do
                        if not floorY or fy==floorY then
                            for x=0,W-1 do
                                local f=_CHLHelpers.tileAt("fg",x,fy)
                                local gap=_CHLHelpers.tileAt("fg",x,fy-1)
                                local bg=_CHLHelpers.tileAt("bg",x,fy-1)
                                if stairHole(x,fy) then
                                    if f~=0 then
                                        missing+=1
                                        if f and not diggable(f) then blocked+=1 end
                                    end
                                elseif not solidFloor(f) then missing+=1 end
                                if gap==nil or (not passable(gap,x,fy-1) and diggable(gap)) then
                                    missing+=1
                                elseif not passable(gap,x,fy-1) then
                                    blocked+=1 -- preserved fixture, not unfinished Dirt
                                end
                                if bg==nil or (bg~=0 and diggable(bg)) then missing+=1 end
                            end
                        end
                    end
                    return missing,blocked
                end
                builder.saveTemplate=function(left)
                    builder.template.left=left
                    if type(writefile)~="function" then
                        print("[DIRT TEMPLATE] memory only | writefile unavailable")
                        return
                    end
                    local ok,why=pcall(function()
                        if type(makefolder)=="function" then
                            if type(isfolder)~="function" or not isfolder("ChliseHub") then
                                pcall(makefolder,"ChliseHub")
                            end
                        end
                        writefile(builder.templateFile,game:GetService("HttpService"):JSONEncode(builder.template))
                    end)
                    print("[DIRT TEMPLATE]",ok and "SAVED" or "SAVE FAILED",ok and builder.templateFile or tostring(why))
                end
                do
                    local missing,blocked=builder.auditTemplate()
                    print("[DIRT TEMPLATE] CHECK | differences",missing,"| protected/unknown",blocked)
                    if missing==0 then
                        builder.progress=nil
                        env.ChliseHubDirtProgress[startWorld]=nil
                        builder.saveTemplate(savedLeft==nil and true or savedLeft)
                        finish("world sudah sesuai template")
                        return
                    end
                end
                -- Level 0: nearest edge first (inclusive), then the far side.
                local px=here()
                local dir
                local nearLeftSide=true
                if not px then finish("karakter tidak tersedia");return end
                if not builder.progress then
                    local nearLeft=px<=W-1-px
                    -- A fresh start chooses the nearest edge, not the old sweep side.
                    tops[startWorld]={y=gy0,left=nearLeft,phase=builder.dirtPhase}
                    builder.saveTemplate(nearLeft)
                    local nearEdge=nearLeft and 2 or W-3
                    -- Like Clear World: walk STRAIGHT to the edge first (one
                    -- navigator move, no work on the way), then build in ONE
                    -- direction. Only if that walk fails, prepare the way.
                    local okS,why=true,nil
                    -- Scan the world row first: straight walk only if every
                    -- column to the edge has an open gap (or walk-through
                    -- object), a solid floor and no Lava around it.
                    local clearPath,badX,badWhy=true,nil,nil
                    local sd=nearEdge<px and -1 or 1
                    for cx=px+sd,nearEdge,sd do
                        if lavaAt(cx,gy) then badWhy="lava"
                        elseif not passable(_CHLHelpers.tileAt("fg",cx,gy),cx,gy) then badWhy="blok di celah"
                        elseif not solidFloor(_CHLHelpers.tileAt("fg",cx,gy+1)) then badWhy="lantai bolong"
                        end
                        if badWhy then clearPath,badX=false,cx;break end
                    end
                    if px~=nearEdge and not clearPath then
                        print("[DIRT FARM] edge path X",badX,"Y",gy,"|",badWhy,
                            "-> prepare path while walking")
                        okS,why=sweep(gy,nearEdge)
                    elseif px~=nearEdge then
                        print("[DIRT FARM] go to edge X",nearEdge,"Y",gy,"| path checked OK")
                        local atEdge=walk(nearEdge,gy)
                        if not atEdge then
                            print("[DIRT FARM] edge walk failed -> prepare path")
                            okS,why=sweep(gy,nearEdge)
                        end
                    end
                    if not okS then
                        finish(why=="empty" and "Dirt habis" or ("Dirt Farm berhenti: "..tostring(why)))
                        return
                    end
                    dir=nearLeft and 1 or -1
                    nearLeftSide=nearLeft
                end
                if builder.progress then nearLeftSide=builder.progress.left end
                -- v1.0.78: DOWN FIRST, then work from the BOTTOM up.
                -- 1) Zigzag stair shaft at the start edge straight down.
                -- 2) Bottom-up passes dig Y and Y-2 (at most two gap rows),
                --    preparing two columns per batch; floors stay intact.
                local rows=builder.dirtRows
                local n=#rows
                local side=nearLeftSide and 0 or W-1
                local inward=nearLeftSide and 1 or -1
                local far=W-1-side
                local function stairCol(k) return (k+builder.dirtPhase)%2==0 and side or side+inward end
                local function gapY(j) return rows[j+1]-1 end
                local function missingSupport(floorY)
                    local missing=0
                    for x=0,W-1 do
                        if not stairHole(x,floorY) and not solidFloor(_CHLHelpers.tileAt("fg",x,floorY)) then
                            missing+=1
                        end
                    end
                    return missing
                end
                local function fail(msg)
                    finish(msg=="empty" and ("Dirt habis | kurang ~"..
                        math.max(0,builder.dirtNeed-builder.placed))
                        or ("Dirt Farm berhenti: "..tostring(msg)))
                end
                local function landOn(sx,ty)
                    local t0=os.clock()
                    while live() and os.clock()-t0<3 do
                        local b=_CHLHelpers.getState()
                        if b and not b.dead and b.grounded
                            and math.floor(b.y-0.475)>=ty then break end
                        task.wait(0.05)
                    end
                    local _,qy=here()
                    return qy==ty
                end
                -- Reference flow: snake DIG downward, then PLACE upward.
                local function edgeWork(y,left,buildAbove)
                    local edge=left and 0 or W-1
                    local step=left and 1 or -1
                    local function closer(x,fy)
                        if reach(x,y) and reach(x,fy) then return true end
                        for _,sx in ipairs({edge+step,edge}) do
                            if not stairHole(sx,y+1) and solidFloor(_CHLHelpers.tileAt("fg",sx,y+1))
                                and passable(_CHLHelpers.tileAt("fg",sx,y),sx,y) and not lavaAt(sx,y) then
                                if walk(sx,y) and reach(x,y) and reach(x,fy) then
                                    print("[DIRT FARM] EDGE CROSS | stand X",sx,"Y",y,"| work X",x)
                                    return true
                                end
                            end
                        end
                        return false
                    end
                    for j=0,1 do
                        local x=edge+step*j
                        closer(x,buildAbove and y-1 or y+1)
                        if not reach(x,y) or not clearGap(x,y) then
                            return false,"celah tepi belum bersih X"..x.." Y"..y
                        end
                        local bg=_CHLHelpers.tileAt("bg",x,y)
                        if bg and bg~=0 and diggable(bg) then
                            return false,"background tepi belum bersih X"..x.." Y"..y
                        end
                        local currentFloor=y+1
                        if stairHole(x,currentFloor) and not clearGap(x,currentFloor) then
                            return false,"lubang tangga bawah belum terbuka X"..x
                        end
                        local fy=buildAbove and y-1 or y+1
                        if not reach(x,fy) then return false,"lantai tepi di luar jangkauan" end
                        if stairHole(x,fy) then
                            if not clearGap(x,fy) or (_CHLHelpers.tileAt("fg",x,fy) or 0)~=0 then
                                return false,"lubang tangga belum terbuka X"..x.." Y"..fy
                            end
                        else
                            local fixed,why=makeFloor(x,fy)
                            if not fixed then return false,why or ("lantai tepi belum terpasang X"..x.." Y"..fy) end
                        end
                    end
                    return true
                end

                -- Clear contact hazards around a stair landing before movement.
                local function stairLavaSafe(x,y)
                    for dx=-1,1 do
                        for dy=-1,1 do
                            local tx,ty=x+dx,y+dy
                            if tx>=0 and tx<W and ty>=0 and ty<world.h
                                and isLava(_CHLHelpers.tileAt("fg",tx,ty)) then
                                if not reach(tx,ty) then
                                    return false,"Lava dekat tangga belum terjangkau X"..tx.." Y"..ty
                                end
                                print("[DIRT FARM LAVA] stair break",tx,ty)
                                if not hit(tx,ty,"fg") or isLava(_CHLHelpers.tileAt("fg",tx,ty)) then
                                    return false,"Lava tangga belum pecah X"..tx.." Y"..ty
                                end
                                local k=(ty-1-gy0)/2
                                if k>=0 and k%1==0 and not stairHole(tx,ty) then
                                    local fixed,why=makeFloor(tx,ty)
                                    if not fixed then return false,why or "pijakan bekas Lava belum siap" end
                                end
                            end
                        end
                    end
                    return true
                end
                local function workRow(k,left,placing,supportOnly)
                    local y=gapY(k)
                    local fromX=left and 2 or W-3
                    local toX=left and W-3 or 2
                    if not live() then return false,"stopped" end
                    local qx,qy=here()
                    if qy~=y then return false,"posisi bukan baris Y"..y end
                    if builder.progress and builder.progress.entered and qx>=2 and qx<=W-3 then
                        print("[DIRT FARM] CONTINUE ROW | Y",y,"| X",qx)
                    else
                    -- Distant entry tiles must be approached before range checks.
                    if math.abs(fromX-qx)>2 then
                        local approached=walk(fromX,y)
                        if not live() then return false,"stopped" end
                        if not approached then
                            local prepared,why=sweep(y,fromX,"place")
                            if not prepared then return false,why or "jalur menuju awal baris belum siap" end
                        end
                        qx,qy=here()
                        if not qx or qy~=y or math.abs(fromX-qx)>2 then
                            return false,"belum mendekati awal baris X"..fromX.." Y"..y
                        end
                    end
                    -- Prepare only the nearby entrance and stair column.
                    local entryDir=fromX>=qx and 1 or -1
                    for tx=qx,fromX,entryDir do
                        if not reach(tx,y) or not clearGap(tx,y) then
                            return false,"celah masuk belum siap X"..tx.." Y"..y
                        end
                        if _CHLHelpers.tileAt("fg",tx,y)==nil then
                            return false,"data celah masuk belum tersedia X"..tx
                        end
                    end
                    if not solidFloor(_CHLHelpers.tileAt("fg",fromX,y+1)) then
                        return false,"pijakan masuk belum tersedia; lantai perlu dibangun dari baris bawah"
                    end
                    if not walk(fromX,y) then return false,"gagal masuk lintasan X"..fromX end
                    local ready,reason=edgeWork(y,left,placing)
                    if not ready then return false,reason end
                    builder.progress.entered=true
                    if builder.progressSave then builder.progressSave(true) end
                    end
                    print("[DIRT FARM] PHASE",placing and "PLACE UP" or "DIG DOWN",
                        "| Y",y,"| direction",left and "RIGHT" or "LEFT")
                    -- Include the upper gap at the entry column too.
                    if not supportOnly and k>0 and reach(fromX,y-2) and not clearUpper(fromX,y-2) then
                        return false,"celah atas awal belum bersih"
                    end
                    builder.triple={up=k>0 and not supportOnly,down=false,place=placing}
                    local ok,err=sweep(y,toX,"triple")
                    builder.triple=nil
                    if not ok then return false,err end
                    -- Audit the supporting floor as well as the confirmed ceiling.
                    if placing then
                        task.wait(0.35)
                        local fix={}
                        for x=0,W-1 do
                            if not stairHole(x,y+1) and not solidFloor(_CHLHelpers.tileAt("fg",x,y+1)) then
                                fix[#fix+1]=x
                            end
                        end
                        print("[DIRT FARM] ROW VERIFY | floor",y+1,"| still missing",#fix)
                        local origin=here() or 0
                        local ascend=not fix[1] or math.abs(origin-fix[1])<=math.abs(origin-fix[#fix])
                        table.sort(fix,function(a,b) return ascend and a<b or (not ascend and a>b) end)
                        for _,fx in ipairs(fix) do
                            if not live() then return false,"stopped" end
                            if not solidFloor(_CHLHelpers.tileAt("fg",fx,y+1)) then
                                if not reach(fx,y+1) and not walk(fx,y) then
                                    return false,"jalur perbaikan lantai gagal X"..fx.." Y"..y
                                end
                                local placed,why=makeFloor(fx,y+1)
                                if why=="empty" then return false,"empty" end
                                print("[DIRT FARM] ROW REPAIR | X",fx,"Y",y+1,"|",placed and "ok" or tostring(why))
                            end
                        end
                    end
                    -- Repair any remaining deferred upper tiles before leaving the row.
                    if builder.pendingUpper and not supportOnly then
                        local repair={}
                        for key,t in pairs(builder.pendingUpper) do
                            if t.y==y-2 and t.x>=2 and t.x<=W-3 then
                                repair[#repair+1]={key=key,x=t.x,y=t.y}
                            end
                        end
                        local repairOrigin=here()
                        table.sort(repair,function(a,b)
                            return math.abs(a.x-repairOrigin)<math.abs(b.x-repairOrigin)
                        end)
                        for _,t in ipairs(repair) do
                            if not live() then return false,"stopped" end
                            local fixed=false
                            for attempt=1,2 do
                                if walk(t.x,y) and clearUpper(t.x,t.y) then fixed=true;break end
                            end
                            if not fixed then return false,"sisa tile atas belum terjangkau X"..t.x.." Y"..t.y end
                            builder.pendingUpper[t.key]=nil
                            if builder.progressSave then builder.progressSave(true) end
                        end
                        if #repair>0 and not walk(toX,y) then
                            return false,"gagal kembali ke ujung setelah memperbaiki sisa tile"
                        end
                    end
                    -- Confirm the upper gap before certifying the pair as complete.
                    -- A stopped batch may not have reached its deferred-target write yet.
                    if k>0 and not supportOnly then
                        for x=2,W-3 do
                            local f,b=_CHLHelpers.tileAt("fg",x,y-2),_CHLHelpers.tileAt("bg",x,y-2)
                            if diggable(f) or (f==0 and diggable(b)) then
                                builder.pendingUpper[x..":"..(y-2)]={x=x,y=y-2}
                                builder.progress.paired=false
                                if builder.progressSave then builder.progressSave(true) end
                                if not live() then return false,"stopped" end
                                if not reach(x,y-2) and not walk(x,y) then
                                    return false,"sisa break Dirt belum terjangkau X"..x.." Y"..(y-2)
                                end
                                if not clearUpper(x,y-2) then return false,"sisa break Dirt belum selesai X"..x.." Y"..(y-2) end
                                builder.pendingUpper[x..":"..(y-2)]=nil
                            end
                        end
                    end
                    local ready,reason=edgeWork(y,not left,placing)
                    if not ready then return false,reason end
                    local remaining,blocked=builder.auditTemplate(y+1)
                    print("[DIRT TEMPLATE] ROW CHECK | floor",y+1,"| differences",remaining,"| blocked",blocked)
                    if remaining>0 then
                        local reopened=0
                        for _,hx in ipairs({0,1,W-2,W-1}) do
                            local f=_CHLHelpers.tileAt("fg",hx,y+1)
                            if stairHole(hx,y+1) and f and f~=0 and diggable(f) then
                                if not live() then return false,"stopped" end
                                local sx=hx<=1 and hx+1 or hx-1
                                if stairHole(sx,y+1) then sx=hx<=1 and hx+2 or hx-2 end
                                if (reach(hx,y+1) or walk(sx,y)) and hit(hx,y+1,"fg") then
                                    reopened+=1
                                    print("[DIRT TEMPLATE] REOPEN stair hole | X",hx,"Y",y+1)
                                end
                            end
                        end
                        if reopened>0 then
                            remaining,blocked=builder.auditTemplate(y+1)
                            print("[DIRT TEMPLATE] ROW RECHECK | floor",y+1,"| differences",remaining,"| blocked",blocked)
                        end
                    end
                    if remaining>0 then return false,"baris belum sesuai Y"..(y+1).." | sisa "..remaining end
                    if placing then
                        -- v1.0.130: list the ceiling tiles that are still
                        -- wrong and REPAIR them (walk under, place/clear)
                        -- before giving up on the row.
                        local function ceilingLeft()
                            local list={}
                            for x=0,W-1 do
                                local id=_CHLHelpers.tileAt("fg",x,y-1)
                                if stairHole(x,y-1) then
                                    if id~=0 then list[#list+1]={x=x,hole=true,id=id} end
                                elseif not solidFloor(id) then
                                    list[#list+1]={x=x,hole=false,id=id}
                                end
                            end
                            return list
                        end
                        local left0=ceilingLeft()
                        for _,t in ipairs(left0) do
                            print("[DIRT FARM] CEILING MISSING | X",t.x,"Y",y-1,
                                "| tile",tostring(t.id),"|",t.hole and "stair hole must be empty" or "needs Dirt")
                        end
                        for _,t in ipairs(left0) do
                            if not live() then return false,"stopped" end
                            for attempt=1,2 do
                                local qx=here()
                                if (not qx or not reach(t.x,y-1)) and not walk(t.x,y) then
                                    return false,"jalur perbaikan plafon gagal X"..t.x.." Y"..y
                                end
                                if t.hole then
                                    clearGap(t.x,y-1)
                                else
                                    local _,why=makeFloor(t.x,y-1)
                                    if why=="empty" then return false,"empty" end
                                end
                                local id=_CHLHelpers.tileAt("fg",t.x,y-1)
                                if (t.hole and id==0) or (not t.hole and solidFloor(id)) then
                                    print("[DIRT FARM] CEILING REPAIRED | X",t.x,"Y",y-1)
                                    break
                                end
                            end
                        end
                        local missing=#ceilingLeft()
                        print("[DIRT FARM] CEILING CHECK | floor",y-1,"| remaining",missing)
                        if missing>0 then return false,"lantai di atas kepala belum selesai Y"..(y-1) end
                    end
                    -- Both walking gaps were worked and the separating floor verified.
                    -- Audit the upper partner after climbing instead of sweeping it again.
                    builder.progress.paired=placing and k>0 and not supportOnly
                    if builder.progressSave then builder.progressSave(true) end
                    return true
                end
                local function repairTopRow()
                    local floorY=rows[1]
                    if builder.auditTemplate(floorY)==0 then return true end
                    local px,py=here()
                    local topY=gapY(0)
                    if not px or py~=topY then
                        return false,"belum berada di baris teratas Y"..topY
                    end
                    -- Row zero repairs its own gap/floor; it must not build
                    -- another ceiling above the configured farm boundary.
                    local left=px<=W-1-px
                    builder.progress.left=left
                    builder.progress.entered=false
                    local entry=left and 2 or W-3
                    if reach(entry,floorY)
                        and not solidFloor(_CHLHelpers.tileAt("fg",entry,floorY)) then
                        local built,why=makeFloor(entry,floorY)
                        if not built then return false,why or "pijakan awal baris teratas belum siap" end
                    end
                    if builder.progressSave then builder.progressSave(true) end
                    print("[DIRT FARM] TOP ROW REPAIR | Y",topY)
                    return workRow(0,left,false)
                end
                builder.progress=builder.progress or {version=2,world=tostring(startWorld),w=W,h=world.h,
                    material=itemId,top=gy0,stairPhase=builder.dirtPhase,buildStyle="ceiling-1",row=startIdx,left=nearLeftSide,
                    phase="down",entered=false}
                builder.pendingUpper=type(builder.progress.pending)=="table" and builder.progress.pending or {}
                builder.progress.pending=builder.pendingUpper
                builder.progressSave=function(force)
                    local p=builder.progress
                    if not p then return end
                    p.x,p.y=here()
                    env.ChliseHubDirtProgress[startWorld]=p
                    if not force and os.clock()-(builder.progressSavedAt or 0)<2 then return end
                    builder.progressSavedAt=os.clock()
                    builder.template.progress=p
                    if type(writefile)=="function" then
                        local ok,err=pcall(function()
                            writefile(builder.templateFile,game:GetService("HttpService"):JSONEncode(builder.template))
                        end)
                        if not ok and force then warn("[DIRT FARM] progress save failed",err) end
                    end
                end
                if builder.progress.production then
                    local continued,why=builder.ensureMaterial(builder.progress.production.floorY)
                    if not continued then fail(why);return end
                end
                local function setPhase(phase,row,left)
                    builder.progress.phase=phase
                    builder.progress.row=row
                    builder.progress.left=left
                    builder.progress.entered=false
                    builder.progress.targetX=(phase=="down" or phase=="climb") and (left and 2 or W-3) or (left and W-3 or 2)
                    builder.progressSave(true)
                end
                while live() do
                    local p=builder.progress
                    local c,left=p.row,p.left
                    local y=gapY(c)
                    if p.phase=="down" then
                        if c>=n-1 then
                            setPhase("place",c,left)
                        else
                            -- Descend FIRST at the current edge, then sweep.
                            local ny=gapY(c+1)
                            local edge=left and 0 or W-1
                            local step=left and 1 or -1
                            local hole=(c+builder.dirtPhase)%2==0 and edge or edge+step
                            local standing=hole==edge and edge+step or edge
                            local _,qy=here()
                            if qy~=ny then
                                if qy==y then
                                    local qx=here()
                                    local inner=left and 2 or W-3
                                    if math.abs(qx-standing)>2 then
                                        if not walk(inner,y) then fail("tidak bisa kembali ke tangga terdekat");return end
                                    end
                                    if not clearGap(standing,y) then fail("celah tangga turun belum siap");return end
                                    local fixed,w=makeFloor(standing,y+1)
                                    if not fixed then fail(w or "pijakan awal tangga belum siap");return end
                                    local safe,why=stairLavaSafe(standing,y)
                                    if not safe then fail(why);return end
                                    if not walk(standing,y) then fail("gagal mendekati tangga turun");return end
                                    if not solidFloor(_CHLHelpers.tileAt("fg",hole,ny)) then
                                        fixed,w=makeFloor(hole,ny)
                                        if not fixed then fail(w or "anak tangga sementara belum siap");return end
                                    end
                                    -- Open the entry cell as well as the cell below:
                                    -- a diagonal fall cannot cross solid Dirt at (hole,y).
                                    if not clearGap(hole,y) then fail("tile masuk tangga belum terbuka");return end
                                    if not clearGap(hole,y+1) then fail("lubang turun belum terbuka");return end
                                    if not passable(_CHLHelpers.tileAt("fg",hole,y),hole,y) or not passable(_CHLHelpers.tileAt("fg",hole,y+1),hole,y+1) then
                                        fail("jalur masuk tangga belum terkonfirmasi");return
                                    end
                                    safe,why=stairLavaSafe(hole,y+1)
                                    if not safe then fail(why);return end
                                    if not walk(hole,y+1) then fail("belum turun satu tile");return end
                                elseif qy~=y+1 then
                                    fail("posisi resume tangga tidak sesuai Y"..tostring(qy));return
                                end
                                local fixed,w=makeFloor(hole,ny+1)
                                if not fixed then fail(w or "pijakan bawah belum siap");return end
                                if not clearGap(hole,ny) then fail("celah bawah belum terbuka");return end
                                local safe,why=stairLavaSafe(hole,ny)
                                if not safe then fail(why);return end
                                if not walk(hole,ny) then fail("belum mendarat di Y"..ny);return end
                            end
                            if not live() then return end
                            print("[DIRT FARM] DESCEND | landed Y",ny,"| bottom Y",gapY(n-1))
                            setPhase("down",c+1,left)
                        end
                    elseif p.phase=="sweep" or p.phase=="place" then
                        local placing=p.phase=="place"
                        if placing and c<n-1 and missingSupport(y+1)>0 then
                            -- Recover old saves that climbed before the support floor was finished.
                            local lowerY=gapY(c+1)
                            local atX=here()
                            local stands={}
                            for x=0,W-1 do
                                if builderWalkable(x,lowerY) then stands[#stands+1]=x end
                            end
                            table.sort(stands,function(a,b) return math.abs(a-atX)<math.abs(b-atX) end)
                            local reached=false
                            for i=1,math.min(4,#stands) do
                                if not live() then return end
                                if walk(stands[i],lowerY) then reached=true;break end
                            end
                            if not live() then return end
                            if not reached then fail("lantai Y"..(y+1).." belum siap; jalur kembali ke bawah belum tersedia");return end
                            local actualX=here()
                            setPhase("paircheck",c+1,actualX<=W-1-actualX)
                            builder.progress.supportOnly=true
                            builder.progressSave(true)
                            print("[DIRT FARM] SUPPORT RECOVER | build floor",y+1,"from Y",lowerY)
                            continue
                        end
                        if placing and c==0 then
                            local repaired,reason=repairTopRow()
                            if not live() then return end
                            if not repaired then fail(reason);return end
                            break
                        end
                        local ok,why=workRow(c,left,placing)
                        if not live() then return end
                        if not ok then fail(why);return end
                        if placing then
                            if c==0 then break end
                            setPhase("climb",c,not left)
                        else
                            setPhase(c>=n-1 and "place" or "down",c,not left)
                        end
                    elseif p.phase=="paircheck" then
                        -- This upper row was already worked by the previous sweep.
                        -- Only visit mismatches; never run another full sweep.
                        local missing=builder.auditTemplate(y+1)
                        print("[DIRT FARM] PAIR CHECK | Y",y,"| remaining",missing)
                        if missing>0 then
                            local missingFloor=false
                            for x=2,W-3 do
                                if not stairHole(x,y+1) and not solidFloor(_CHLHelpers.tileAt("fg",x,y+1)) then
                                    missingFloor=true;break
                                end
                            end
                            if missingFloor then
                                builder.progress.paired=false
                                local atX=here()
                                setPhase("place",c,atX<=W-1-atX)
                                continue
                            end
                            local repairs={}
                            for x=0,W-1 do
                                local f=_CHLHelpers.tileAt("fg",x,y+1)
                                local g=_CHLHelpers.tileAt("fg",x,y)
                                local bg=_CHLHelpers.tileAt("bg",x,y)
                                local badFloor=stairHole(x,y+1) and f~=0
                                    or (not stairHole(x,y+1) and not solidFloor(f))
                                if badFloor or g==nil or not passable(g,x,y)
                                    or bg==nil or (bg~=0 and diggable(bg)) then
                                    repairs[#repairs+1]=x
                                end
                            end
                            local origin=here()
                            local ascend=not repairs[1] or math.abs(origin-repairs[1])<=math.abs(origin-repairs[#repairs])
                            table.sort(repairs,function(a,b) return ascend and a<b or (not ascend and a>b) end)
                            for _,x in ipairs(repairs) do
                                if not live() then return end
                                local standX=math.clamp(x,2,W-3)
                                if not walk(standX,y) then fail("sisa pasangan belum terjangkau X"..x.." Y"..y);return end
                                local safe,why=stairLavaSafe(x,y)
                                if not safe then fail(why);return end
                                if not clearGap(x,y) then fail("sisa celah pasangan belum bersih X"..x);return end
                                if stairHole(x,y+1) then
                                    if not clearGap(x,y+1) then fail("sisa lubang tangga belum terbuka X"..x);return end
                                else
                                    local fixed,w=makeFloor(x,y+1)
                                    if not fixed then fail(w or "sisa lantai pasangan belum terpasang");return end
                                end
                            end
                            if builder.auditTemplate(y+1)>0 then fail("pasangan belum sesuai template");return end
                        end
                        if c==0 then break end
                        builder.progress.paired=false
                        local actualX=here()
                        if missingSupport(y-1)>0 then
                            if not p.supportOnly then
                                p.left=actualX<=W-1-actualX
                                p.entered=false;p.supportOnly=true
                                builder.progressSave(true)
                            end
                            print("[DIRT FARM] SUPPORT PASS | Y",y,"| prepare floor",y-1,"| no upper break")
                            local built,why=workRow(c,p.left,true,true)
                            if not live() then return end
                            if not built then fail(why);return end
                            if missingSupport(y-1)>0 then fail("pijakan atas Y"..(y-1).." belum selesai");return end
                            p.supportOnly=nil
                            actualX=here()
                            builder.progressSave(true)
                        end
                        print("[DIRT FARM] PAIR DONE | skip resweep Y",y,"| next pair Y",gapY(c-1))
                        setPhase("climb",c,actualX<=W-1-actualX)
                    elseif p.phase=="climb" then
                        local upperY=gapY(c-1)
                        local edge=left and 0 or W-1
                        local step=left and 1 or -1
                        local hole=(c-1+builder.dirtPhase)%2==0 and edge or edge+step
                        local landing=hole==edge and edge+step or edge
                        local _,qy=here()
                        if qy~=upperY then
                            if not walk(hole,y) then fail("gagal mendekati tangga naik");return end
                            -- Clear the takeoff column at BOTH heights.
                            -- The upper walking gap is needed by the stair edge.
                            if not clearGap(hole,upperY+1) or not clearGap(hole,upperY)
                                or not clearGap(landing,upperY) then
                                fail("jalur naik belum terbuka");return
                            end
                            -- The native tight-stair route only needs the takeoff
                            -- gap. Landing headroom is opened AFTER landing in reach.
                            local fixed,w=makeFloor(landing,upperY+1)
                            if not fixed then fail(w or "pijakan naik belum siap");return end
                            local safe,why=stairLavaSafe(landing,upperY)
                            if not safe then fail(why);return end
                            if not walk(landing,upperY) then fail("gagal naik ke Y"..upperY);return end
                        end
                        if not live() then return end
                        if stairHole(landing,upperY-1) then
                            if not reach(landing,upperY-1) or not clearGap(landing,upperY-1) then
                                fail("lubang tangga atas belum terbuka setelah mendarat");return
                            end
                        end
                        setPhase(p.paired and "paircheck" or "place",c-1,left)
                    end
                end
                if not live() then return end
                local remaining=builder.auditTemplate()
                if remaining>0 then fail("template belum selesai | sisa "..remaining);return end
                builder.progress=nil
                builder.template.progress=nil
                env.ChliseHubDirtProgress[startWorld]=nil
                builder.saveTemplate(nearLeftSide)
                finish("Dirt Farm selesai sesuai template ("..n.." lantai)")
            end)
            if builder.active and builder.rev==rev then
                stopBuilder((not ok and ("error: "..tostring(err)))
                    or (refs.worldKey()~=startWorld and "world berubah")
                    or "selesai")
            end
        end)
    end
    builder.toggle=builderSection:Toggle({Title="Auto Dirt Farm",Value=false,
        Desc="Bangun lantai di atas kepala per baris. Bahan kurang diproduksi dari seed. OFF menyimpan progres.",
        Callback=function(on)
            if builder.syncing then return end
            if on then
                builder.dirtRun()
                if not builder.active then
                    -- Start refused (material, other automation, not grounded)
                    builder.syncing=true
                    pcall(function() builder.toggle:Set(false) end)
                    builder.syncing=false
                end
            elseif builder.active then
                stopBuilder("manual")
            end
        end})
    occupied=function()
        local farm=env.ChliseHubFarmRuntime
        return running or breakRunning or dropPause or guardPaused
            or env.ChliseHubMovementOwner~=nil
            or (farm and type(farm.running)=="function" and farm.running())
    end
    function builder.wSafe(x,y,state)
        return x>=0 and y>=0 and x<world.w and y<world.h
            and _CHLHelpers.canBuild(x,y) and _CHLHelpers.inRange(state,x,y)
    end
    function builder.wLavaId(id)
        local item=id and db[id]
        return type(item)=="table" and tostring(item.name or ""):lower()=="lava"
    end
    function builder.wBreakable(id)
        local v=id and db[id]
        if type(v)~="table" then return false end
        if v.lock or v.area or v.guildLock or v.vend or v.display then return false end
        -- Lava may be deadly/hurt on contact, but can be punched from safety.
        -- ALL other hazardous blocks keep their original protection.
        if (v.deadly or v.hurts or v.laser) and not builder.wLavaId(id) then return false end
        local hits=v.kind=="seed" and 20 or tonumber(v.hits)
        return hits~=nil and hits>0
    end
    builder.wClearBg=true -- v1.0.169: field, not local (200-local limit)
    group:Toggle({Title="Clear Background",Value=true,
        Desc="FG dulu, kemudian BG bila FG sudah kosong",
        Callback=function(v) builder.wClearBg=v==true end})
    -- A world-wide pass selects one top-down FG/BG target at a time. A
    -- bounded skip cache prevents oscillation around impossible corridors.
    -- Clear World: two HIGH rows per horizontal band. At the far edge
    -- open two tiles below, turn once, then sweep back.
    -- Periodic band audits retry missed tiles before descending again.
    -- PNB native punch/speed are reused; its saved grid is independent.
    local function clearWorldLoop(run,originalWorld)
        local nav=env.ChliseHubWorldBuilderNav
        if nav then
            local sharedNav=nav
            nav={walk=function(x,y,fresh,onStep)
                return sharedNav.walk(x,y,fresh,onStep,{localScan=true})
            end}
        end
        local sweep={round=0,focus=nil,waitingX=nil,waitingAt=0,
            navFailures=0,lastMissed=math.huge,stalled=0,lavaBusy=false}
        local progress=0
        -- Anchor the band at the actual player's tile, never at map Y=0.
        local initialState=_CHLHelpers.getState()
        if not initialState or initialState.dead then stop("Clear World: posisi karakter tidak tersedia");return end
        local bandTop=math.max(0,math.min(world.h-1,math.floor(initialState.y-0.475)))
        -- ALWAYS navigate LEFT before the first lane. The initial run only
        -- positions and digs the 2-tile shaft; it does NOT sweep to the right
        -- from the player's spawn column.
        local direction=-1
        local cursor=0
        local audit=0
        print("[WORLD CLEAR START] from",math.floor(initialState.x),
            math.floor(initialState.y-0.475),
            "| find remaining FG/BG targets")
        local lavaTiles={} -- coordinate cache, built once at Clear World startup
        local function live()
            return active and revision==run and world==originalWorld
        end
        local function candidate(x,y)
            if x<0 or x>=world.w or y<0 or y>=world.h then return nil end
            local spawn=rawget(world,"spawn")
            if spawn and spawn.X==x and spawn.Y==y then return nil end
            if not _CHLHelpers.canBuild(x,y) then return nil end
            local fg=_CHLHelpers.tileAt("fg",x,y)
            if builder.wBreakable(fg) then return "fg",fg end
            if fg==0 and builder.wClearBg then
                local bg=_CHLHelpers.tileAt("bg",x,y)
                if builder.wBreakable(bg) then return "bg",bg end
            end
            return nil
        end
        local function workAt(x,y)
            local layer,id=candidate(x,y)
            if layer=="fg" and builder.wLavaId(id) then
                lavaTiles[y*world.w+x]={x=x,y=y}
            end
            if not layer then return nil end
            return {x=x,y=y,idx=y*world.w+x,layer=layer,id=id}
        end
        -- Verify the current target rows before selecting lower remaining work.
        -- Include BG after the live FG at each tile is gone.
        local function countBand()
            local n,firstX,firstY=0,nil,nil
            local scanned=0
            -- Return the exact leftover coordinate. The audit must aim at
            -- this tile, not blindly go to the opposite world edge.
            for x=0,world.w-1 do
                for y=bandTop,math.min(world.h-1,bandTop+1) do
                    if workAt(x,y) then
                        n+=1
                        if firstX==nil then firstX,firstY=x,y end
                    end
                    scanned+=1
                    if scanned%160==0 then task.wait() end
                    if not live() then return n,firstX,firstY end
                end
            end
            return n,firstX,firstY
        end
        -- Discover lava only in the active band or the requested corridor.
        local function scanLava(left,right,top,bottom)
            for y=math.max(0,top),math.min(world.h-1,bottom) do
                for x=math.max(0,left),math.min(world.w-1,right) do
                    local index=y*world.w+x
                    if builder.wLavaId(_CHLHelpers.tileAt("fg",x,y)) then
                        lavaTiles[index]={x=x,y=y}
                    else lavaTiles[index]=nil end
                end
            end
        end
        local function liveLava()
            -- Only entries discovered by the initial scan (or workAt) are
            -- considered. Do not rescan 6,000 world tiles every farm tick.
            for index,t in pairs(lavaTiles) do
                if not builder.wLavaId(_CHLHelpers.tileAt("fg",t.x,t.y)) then
                    lavaTiles[index]=nil
                end
            end
        end
        local function closestLavaInRange(body)
            local chosen,score=nil,math.huge
            if not body or body.dead or not body.grounded then return nil end
            local px,py=math.floor(body.x),math.floor(body.y-0.475)
            scanLava(px-3,px+3,py-3,py+3)
            for index,t in pairs(lavaTiles) do
                if not builder.wLavaId(_CHLHelpers.tileAt("fg",t.x,t.y)) then
                    lavaTiles[index]=nil
                elseif _CHLHelpers.inRange(body,t.x,t.y) then
                    local dx=t.x+0.5-body.x
                    local dy=t.y+0.5-(body.y-0.475)
                    local d=dx*dx+dy*dy
                    if d<score then chosen,score=t,d end
                end
            end
            return chosen
        end

        function sweep.placeLavaFloor(x,y,dirt)
            if not live() or guardPaused or dropPause then return false end
            if _CHLHelpers.tileAt("fg",x,y)~=0 or not _CHLHelpers.canBuild(x,y) then return false end
            local body=_CHLHelpers.getState()
            if not body or body.dead or not _CHLHelpers.inRange(body,x,y) then return false end
            local before=_CHLHelpers.countItem(dirt)
            if before<=0 then return false end
            local ok,result=pcall(refs.place,"fg",x,y,dirt,false,false)
            task.wait(0.25)
            if not ok or result==false or _CHLHelpers.tileAt("fg",x,y)~=dirt then return false end
            placed+=1
            if _CHLHelpers.countItem(dirt)==before then
                local bag=_CHLHelpers.getGameInventory()
                if bag and type(bag.remove)=="function" then
                    pcall(function() bag:remove(dirt,1) end)
                    _CHLHelpers.refreshInventoryGui(bag)
                end
            end
            print("[WORLD CLEAR LAVA FLOOR]",x,y)
            return true
        end
        function sweep.prepareLava(t)
            local body=_CHLHelpers.getState()
            if not body or body.dead or not body.grounded then return false end
            local below=db[_CHLHelpers.tileAt("fg",t.x,t.y+1) or 0]
            local safeBelow=t.y+1<world.h and type(below)=="table"
                and (below.solid==true or below.platform==true)
                and not below.deadly and not below.hurts and not below.laser
                and _CHLHelpers.tileAt("fg",t.x,t.y-1)==0
            if safeBelow then
                print("[WORLD CLEAR LAVA SAFE BELOW]",t.x,t.y,"| landing",t.y+1)
                return true,nil
            end
            local needsFloor=t.y>=bandTop+2
            local supporting=t.y==math.floor(body.y-0.475)+1
                and math.abs(t.x+0.5-body.x)<0.81
            local dirt=nil
            if needsFloor or supporting then
                for id,item in pairs(db) do
                    if type(id)=="number" and type(item)=="table"
                        and tostring(item.name or ""):lower()=="dirt"
                        and item.solid==true and not item.deadly and not item.hurts
                        and _CHLHelpers.countItem(id)>0 then dirt=id;break end
                end
                if not dirt then
                    stop("Lava membutuhkan Dirt untuk pijakan aman | X"..t.x.." Y"..t.y)
                    return false
                end
            end
            if supporting then
                local moved=false
                for gap=1,2 do
                    for side=-1,1,2 do
                        if not live() or guardPaused or dropPause then return false end
                        local x,y=t.x+side*gap,t.y-1
                        if x<0 or x>=world.w or y<1 then continue end
                        if not _CHLHelpers.inRange({x=x+0.5,y=y+0.999},t.x,t.y) then continue end
                        local fg=_CHLHelpers.tileAt("fg",x,y)
                        if fg~=0 or _CHLHelpers.tileAt("fg",x,y-1)~=0 then continue end
                        if not builderWalkable(x,y)
                            and _CHLHelpers.tileAt("fg",x,y+1)==0 then
                            if _CHLHelpers.countItem(dirt)<2 then continue end
                            sweep.placeLavaFloor(x,y+1,dirt)
                        end
                        if builderWalkable(x,y) and nav and type(nav.walk)=="function" then
                            pcall(nav.walk,x,y,true)
                            body=_CHLHelpers.getState()
                            if body and body.grounded and not body.dead
                                and math.floor(body.x)==x and math.floor(body.y-0.475)==y
                                and math.abs(t.x+0.5-body.x)>=0.81
                                and _CHLHelpers.inRange(body,t.x,t.y) then
                                moved=true;break
                            end
                        end
                    end
                    if moved then break end
                end
                if not moved then
                    stop("Lava: belum ada pijakan pengganti aman | X"..t.x.." Y"..t.y)
                    return false
                end
            end
            return true,(needsFloor or supporting) and dirt or nil
        end

        local function punchLava(t)
            if not live() then return false end
            local safe,floorDirt=sweep.prepareLava(t)
            if not safe then return false end
            if not _CHLHelpers.canBuild(t.x,t.y) or not builder.wBreakable(_CHLHelpers.tileAt("fg",t.x,t.y)) then
                stop("Lava X"..t.x.." Y"..t.y.." protected / not breakable")
                return false
            end
            print("[WORLD CLEAR LAVA FIRST] x",t.x,"y",t.y)
            for attempt=1,32 do
                if not live() or guardPaused or dropPause then return false end
                local id=_CHLHelpers.tileAt("fg",t.x,t.y)
                if not builder.wLavaId(id) then
                    lavaTiles[t.y*world.w+t.x]=nil
                    if floorDirt and _CHLHelpers.tileAt("fg",t.x,t.y)==0 then
                        if not sweep.placeLavaFloor(t.x,t.y,floorDirt) then
                            stop("Lava hancur, pemulihan lantai belum terkonfirmasi | X"..t.x.." Y"..t.y)
                            return false
                        end
                    end
                    print("[WORLD CLEAR LAVA CLEARED]",t.x,t.y,
                        "| attempts",attempt-1)
                    return true
                end
                local body=_CHLHelpers.getState()
                if not body or body.dead or not _CHLHelpers.inRange(body,t.x,t.y) then
                    stop("Lava not in safe punch range X"..t.x.." Y"..t.y)
                    return false
                end
                local ok,err=_CHLHelpers.punchVisual(punch,t.x,t.y)
                if not ok then
                    stop("Lava native punch failed: "..tostring(err))
                    return false
                end
                task.wait(math.max(0.14,breakSpeed/1000))
                if _CHLHelpers.tileAt("fg",t.x,t.y)==0 then
                    cleared+=1;progress+=1
                end
            end
            stop("Lava X"..t.x.." Y"..t.y..
                " not destroyed; Clear World stopped before movement")
            return false
        end
        local function interceptLava(goalX,goalY)
            local state=_CHLHelpers.getState()
            if not state or state.dead or not state.grounded then return false end
            local sx=math.floor(state.x)
            local sy=math.floor(state.y-0.475)
            local dir=goalX>sx and 1 or (goalX<sx and -1 or 0)
            if dir==0 then return false end
            scanLava(math.min(sx,goalX),math.max(sx,goalX),
                math.min(sy,goalY)-1,math.max(sy,goalY)+1)
            local nearest,distance=nil,math.huge
            for index,t in pairs(lavaTiles) do
                if not builder.wLavaId(_CHLHelpers.tileAt("fg",t.x,t.y)) then
                    lavaTiles[index]=nil
                elseif (t.x-sx)*dir>=0 and (goalX-t.x)*dir>=0
                    -- Body and immediate support of this route only. Lava
                    -- below an intact floor belongs to a later band.
                    and t.y>=math.min(sy,goalY)-1
                    and t.y<=math.max(sy,goalY)+1 then
                    local d=math.abs(t.x-sx)
                    if d<distance then nearest,distance=t,d end
                end
            end
            if not nearest then return false end
            if _CHLHelpers.inRange(state,nearest.x,nearest.y) then
                punchLava(nearest)
                return true
            end
            if not nav or type(nav.walk)~="function" then
                stop("Clear World: navigator unavailable")
                return true
            end
            -- Advance over the verified existing floor before seeking a punch stand.
            if distance>1 then
                local advance=0
                for step=1,math.min(4,distance-3) do
                    local x=sx+dir*step
                    local id=_CHLHelpers.tileAt("fg",x,sy)
                    local item=id and db[id]
                    if not builderWalkable(x,sy) or not _CHLHelpers.canBuild(x,sy)
                        or (item and (item.deadly or item.hurts or item.laser)) then break end
                    advance=step
                end
                if advance>0 then
                    local x=sx+dir*advance
                    local ok,reached=pcall(nav.walk,x,sy,true)
                    if not live() or guardPaused or dropPause then return true end
                    local body=_CHLHelpers.getState()
                    if ok and reached and body and body.grounded
                        and math.floor(body.x)==x and math.floor(body.y-0.475)==sy then
                        print("[WORLD CLEAR LAVA WALK CLOSER]",x,sy,"| lava",nearest.x,nearest.y)
                        return true
                    end
                end

                -- A cleared lava tile can expose a safe floor one row lower.
                -- Try the adjacent supported step before a distant punch stand.
                for delta=1,-1,-2 do
                    local x,y=sx+dir,sy+delta
                    local id=_CHLHelpers.tileAt("fg",x,y)
                    local item=id and db[id]
                    if builderWalkable(x,y) and _CHLHelpers.canBuild(x,y)
                        and _CHLHelpers.tileAt("fg",x,y-1)==0
                        and not (item and (item.deadly or item.hurts or item.laser)) then
                        local ok,reached=pcall(nav.walk,x,y,true)
                        if not live() or guardPaused or dropPause then return true end
                        local body=_CHLHelpers.getState()
                        if ok and reached and body and body.grounded
                            and math.floor(body.x)==x and math.floor(body.y-0.475)==y then
                            print("[WORLD CLEAR LAVA STEP CLOSER]",x,y,"| lava",nearest.x,nearest.y)
                            return true
                        end
                    end
                end
            end
            -- Include the adjacent column: at a diagonal distance of two
            -- rows it can be the ONLY safe stand within punch range 2.5.
            local stands={}
            for gap=1,math.ceil(MAX_RANGE)+1 do
                local x=nearest.x-dir*gap
                for y=math.max(1,nearest.y-1),math.min(world.h-2,nearest.y+1) do
                    if x>=0 and x<world.w and y>=1 and y<world.h-1
                        and builderWalkable(x,y) then
                        local fg=_CHLHelpers.tileAt("fg",x,y)
                        local item=fg and db[fg]
                        if not (item and (item.deadly or item.hurts or item.laser))
                            and _CHLHelpers.inRange({x=x+0.5,y=y+0.999},nearest.x,nearest.y) then
                            stands[#stands+1]={x=x,y=y}
                        end
                    end
                end
            end
            -- A rejected route to one stand is not proof all stands fail.
            local lastWhy="no safe approach tile"
            for _,stand in ipairs(stands) do
                if not live() or guardPaused or dropPause then return true end
                print("[WORLD CLEAR LAVA APPROACH]",nearest.x,nearest.y,
                    "| staging",stand.x,stand.y)
                local ok,reached,reason=pcall(nav.walk,stand.x,stand.y)
                if not live() or guardPaused or dropPause then return true end
                local arrived=_CHLHelpers.getState()
                if arrived and not arrived.dead and arrived.grounded
                    and _CHLHelpers.inRange(arrived,nearest.x,nearest.y) then
                    punchLava(nearest)
                    return true
                end
                lastWhy=tostring(reason or reached)
            end
            stop("Lava X"..nearest.x.." Y"..nearest.y..
                " | jalur aman belum tersedia: "..lastWhy)
            return true
        end
        -- One punch coroutine; movement is handled independently below.
        -- The worker targets ONLY the current two-row band.
        local function punchInBand(x,y,body)
            if x<0 or x>=world.w or y<bandTop or y>bandTop+1 then return false end
            if not _CHLHelpers.inRange(body,x,y) then return false end
            local layer,id=candidate(x,y)
            if not layer then return false end
            local px=math.floor(body.x)
            local py=math.floor(body.y-0.475)
            -- Do not punch a supporting floor while the avatar stands on it.
            if layer=="fg" and y==py+1 and x==px then return false end
            local ok,ret=_CHLHelpers.punchVisual(punch,x,y)
            if not ok or ret==false then return false end
            task.wait(math.max(0.14,breakSpeed/1000))
            local nextLayer,nextId=candidate(x,y)
            if nextLayer~=layer or nextId~=id then
                cleared+=1
                progress+=1
            end
            return true
        end
        local function punchNear()
            local body=_CHLHelpers.getState()
            if not body or body.dead or not body.grounded then return false end
            local px=math.floor(body.x)
            local left=math.max(0,px-2)
            local right=math.min(world.w-1,px+2)
            local width=right-left+1
            if width<=0 then return false end
            -- Prioritise the corridor in front, then round-robin both layers
            -- to avoid starving BG or repeatedly punching the same tile.
            if sweep.focus and math.abs(sweep.focus-px)<=2 then
                if punchInBand(sweep.focus,bandTop,body) then return true end
                if punchInBand(sweep.focus,bandTop+1,body) then return true end
            end
            for step=0,width*2-1 do
                local slot=(sweep.round+step)%(width*2)
                local x=direction==1 and left+(slot%width)
                    or right-(slot%width)
                local y=bandTop+math.floor(slot/width)
                if punchInBand(x,y,body) then
                    sweep.round=(slot+1)%(width*2)
                    return true
                end
            end
            return false
        end

        -- Keep the unfinished band when World Action is stopped and restarted.
        if builder.clearRecovery and builder.clearRecovery.world==world then
            bandTop=builder.clearRecovery.bandTop
            cursor=builder.clearRecovery.cursor
            direction=builder.clearRecovery.direction
        end

        function sweep.recover()
            local body=_CHLHelpers.getState()
            if not body or body.dead or not body.grounded then return true end
            if not nav or type(nav.walk)~="function" then return false end
            local px,py=math.floor(body.x),math.floor(body.y-0.475)
            local target=workAt(cursor,bandTop) or workAt(cursor,bandTop+1)
            if not target then return false end
            local function distance(x,y)
                return (x-target.x)^2+(y-target.y)^2
            end
            local currentDistance=distance(px,py)
            local stands,seen={},{}
            local function addStand(x,y)
                local key=x..":"..y
                if seen[key] then return end
                seen[key]=true
                if x==px and y==py then return end
                if not builderWalkable(x,y) or not _CHLHelpers.canBuild(x,y)
                    or _CHLHelpers.tileAt("fg",x,y-1)~=0 then return end
                local meta=db[_CHLHelpers.tileAt("fg",x,y) or 0]
                if meta and (meta.deadly or meta.hurts or meta.laser) then return end
                local reaches=_CHLHelpers.inRange({x=x+0.5,y=y+0.999},target.x,target.y)
                if not reaches and distance(x,y)>=currentDistance then return end
                if os.clock()-((sweep.recoveryTried or {})[key] or -math.huge)<3 then return end
                stands[#stands+1]={x=x,y=y,key=key,
                    score=0.35*distance(x,y)+(x-px)^2+(y-py)^2
                        +(reaches and 0 or 4)}
            end
            for x=math.max(0,px-4),math.min(world.w-1,px+4) do
                for y=math.max(1,py-3),math.min(world.h-2,py+3) do addStand(x,y) end
            end
            for x=math.max(0,target.x-2),math.min(world.w-1,target.x+2) do
                for y=math.max(1,target.y-2),math.min(world.h-2,target.y+2) do addStand(x,y) end
            end
            table.sort(stands,function(a,b) return a.score<b.score end)
            sweep.recoveryTried=sweep.recoveryTried or {}
            for index=1,math.min(3,#stands) do
                local stand=stands[index]
                if not live() or guardPaused or dropPause then return true end
                if interceptLava(stand.x,stand.y) then return true end
                sweep.recoveryTried[stand.key]=os.clock()
                local ok,reached=pcall(nav.walk,stand.x,stand.y,true)
                if not live() or guardPaused or dropPause then return true end
                local arrived=_CHLHelpers.getState()
                if ok and reached and arrived and arrived.grounded and not arrived.dead
                    and math.floor(arrived.x)==stand.x
                    and math.floor(arrived.y-0.475)==stand.y then
                    sweep.waitingX=nil
                    print("[WORLD CLEAR EXISTING FOOTING]",stand.x,stand.y,"| target",target.x,target.y)
                    return true
                end
            end
            -- A new block is useful only when it creates a reachable punch stand.
            -- Do not extend a floor toward a distant target.
            body=_CHLHelpers.getState()
            if not body or body.dead or not body.grounded then return true end
            px,py=math.floor(body.x),math.floor(body.y-0.475)
            local toward=target.x>=px and 1 or -1
            for side=1,-1,-2 do
                local x=px+toward*side
                for y=py,py+2 do
                    local standY=y-1
                    local below=db[_CHLHelpers.tileAt("fg",x,y+1) or 0]
                    local naturalLower=type(below)=="table"
                        and (below.solid==true or below.platform==true)
                        and not below.deadly and not below.hurts and not below.laser
                    local key=x..":"..y
                    if x<0 or x>=world.w or y<2 or y>=world.h-1
                        or (naturalLower and _CHLHelpers.inRange(
                            {x=x+0.5,y=y+0.999},target.x,target.y))
                        or not _CHLHelpers.inRange({x=x+0.5,y=standY+0.999},target.x,target.y)
                        or not _CHLHelpers.inRange(body,x,y)
                        or not _CHLHelpers.canBuild(x,y)
                        or _CHLHelpers.tileAt("fg",x,y)~=0
                        or _CHLHelpers.tileAt("fg",x,y-1)~=0
                        or _CHLHelpers.tileAt("fg",x,y-2)~=0
                        or (math.abs(x+0.5-body.x)<=0.81 and y<body.y)
                        or os.clock()-((sweep.placeAttempts or {})[key] or -math.huge)<8 then
                        continue
                    end
                    local dirt=nil
                    for id,item in pairs(db) do
                        if type(id)=="number" and type(item)=="table"
                            and tostring(item.name or ""):lower()=="dirt"
                            and item.solid==true and not item.deadly and not item.hurts
                            and _CHLHelpers.countItem(id)>0 then dirt=id;break end
                    end
                    if not dirt then
                        tell("CLEAR RECOVERY WAIT | perlu 1 Dirt untuk menjangkau X"..target.x.." Y"..target.y)
                        task.wait(0.5)
                        return true
                    end
                    sweep.placeAttempts=sweep.placeAttempts or {}
                    sweep.placeAttempts[key]=os.clock()
                    if sweep.placeLavaFloor(x,y,dirt) then
                        print("[WORLD CLEAR TARGET STEP]",x,y,"| reaches",target.x,target.y)
                        pcall(nav.walk,x,standY,true)
                        if not live() or guardPaused or dropPause then return true end
                        sweep.waitingX=nil
                        return true
                    end
                end
            end
            return false
        end

        -- Rebuild targets from live tiles, including bands left by older runs.
        function sweep.findRemaining(lastY,firstY)
            for y=math.max(0,firstY or 0),math.min(world.h-1,lastY or world.h-1) do
                for x=0,world.w-1 do
                    if workAt(x,y) then return x,y end
                end
                if y%8==7 then task.wait() end
                if not live() then return nil end
            end
            return nil
        end
        do
            local x,y=sweep.findRemaining()
            if not live() then return end
            if x then
                bandTop=y
                cursor=x
                local body=_CHLHelpers.getState()
                direction=body and x<math.floor(body.x) and -1 or 1
                        sweep.focus=x
                sweep.waitingX=nil
                print("[WORLD CLEAR REMAINING SCAN]",x,y,"| highest unfinished band")
            else
                builder.clearRecovery=nil
                stop("world clear verified: no eligible blocks remain")
                return
            end
        end

        -- Sequential punch: no background punch worker during navigation.
        while live() do
            if guardPaused or dropPause then task.wait(0.35);continue end
            do
                builder.clearRecovery={world=world,bandTop=bandTop,cursor=cursor,direction=direction}
            end
            if running or breakRunning
                or (env.ChliseHubFarmRuntime and env.ChliseHubFarmRuntime.running()) then
                stop("other automation started");break
            end
            if bandTop>=world.h then
                -- Full-world verification, including tiles previously skipped.
                -- Do not claim success if inaccessible tiles remain.
                local remaining=0
                local visited=0
                for y=0,world.h-1 do
                    for x=0,world.w-1 do
                        if workAt(x,y) then remaining+=1 end
                        visited+=1
                        if visited%250==0 then task.wait() end
                        if not live() then break end
                    end
                    if not live() then break end
                end
                if remaining==0 then builder.clearRecovery=nil end
                stop(remaining==0 and "world clear verified: no eligible blocks remain"
                    or ("clear scan finished | remaining "..remaining..
                        " unreachable/protected or not yet cleared"))
                break
            end
            -- Lava takes precedence whenever it comes into native punch range.
            -- Do not move to another block until that Lava is verified gone.
            do
                if sweep.lavaBand~=bandTop then
                    lavaTiles={}
                    scanLava(0,world.w-1,bandTop,bandTop+1)
                    sweep.lavaBand=bandTop
                end
                local state=_CHLHelpers.getState()
                local nearbyLava=closestLavaInRange(state)
                if nearbyLava then
                    sweep.lavaBusy=true
                    punchLava(nearbyLava)
                    sweep.lavaBusy=false
                    task.wait(0.08)
                    continue
                end
            end
            -- Punch all nearby work while stopped before any horizontal move.
            if cursor<0 or cursor>=world.w then
                sweep.focus=nil
                local missed,missX,missY=countBand()
                if not live() then break end
                if missed>0 then
                    if missed>=sweep.lastMissed then
                        sweep.stalled+=1
                    else
                        sweep.stalled=0
                    end
                    sweep.lastMissed=missed
                    audit+=1
                    if sweep.stalled>=3 or audit>=12 then
                        stop("Clear World: "..missed..
                            " tiles tersisa di Y"..bandTop.."-"..(bandTop+1)..
                            " | STOP agar tidak melewatkan band")
                        break
                    end
                    local state=_CHLHelpers.getState()
                    local atX=state and math.floor(state.x) or missX
                    direction=missX>=atX and 1 or -1
                    cursor=missX
                    sweep.focus=missX
                    sweep.round=0
                    sweep.waitingX=nil
                    tell("CLEAR VERIFY BAND | remaining "..missed..
                        " | first missed X"..missX.." Y"..missY..
                        " | pass "..audit)
                else
                    local missedX,missedY=sweep.findRemaining(bandTop-1)
                    if not live() then break end
                    if missedX and missedY<bandTop then
                        bandTop=missedY
                        cursor=missedX
                        local body=_CHLHelpers.getState()
                        direction=body and missedX<math.floor(body.x) and -1 or 1
                        sweep.focus=missedX
                        sweep.recoveryTried={}
                        sweep.lastMissed=math.huge
                        sweep.stalled=0
                        audit=0
                        sweep.waitingX=nil
                        tell("CLEAR RETURN TO LEFTOVER | X"..missedX.." Y"..missedY)
                        continue
                    end

                    builder.clearRecovery=nil
                    tell("CLEAR TARGETS VERIFIED | Y"..bandTop.."-"..
                        math.min(world.h-1,bandTop+1).." FG/BG selesai")
                    local nextX,nextY=sweep.findRemaining(world.h-1,bandTop+2)
                    if not live() then break end
                    if nextX==nil then
                        stop("world clear verified: no eligible blocks remain")
                        break
                    end
                    bandTop=nextY
                    cursor=nextX
                    local state=_CHLHelpers.getState()
                    direction=state and nextX<math.floor(state.x) and -1 or 1
                    sweep.focus=nextX
                    sweep.round=0
                    sweep.recoveryTried={}
                    sweep.lastMissed=math.huge
                    sweep.stalled=0
                    sweep.waitingX=nil
                    audit=0
                    print("[WORLD CLEAR NEXT WORK]",nextX,nextY,"| follow existing terrain")

                end
                task.wait(0.10)
                continue
            end
            local body=_CHLHelpers.getState()
            if not body or body.dead then
                stop("Clear World: player hilang saat sweep")
                break
            end
            local px=math.floor(body.x)
            -- Advance the target cursor over empty columns without walking to them.
            local skipped=0
            while cursor>=0 and cursor<world.w
                and not workAt(cursor,bandTop)
                and not workAt(cursor,math.min(world.h-1,bandTop+1)) do
                cursor+=direction
                skipped+=1
                if skipped%32==0 then task.wait() end
                if not live() or guardPaused or dropPause then break end
            end
            if not live() then break end
            if guardPaused or dropPause then continue end
            if skipped>0 then
                sweep.waitingX=nil
                print("[WORLD CLEAR NEXT TARGET]",cursor,"| skipped empty",skipped)
            end
            if cursor<0 or cursor>=world.w then continue end
            -- Punch without moving; keep the target column LOCKED until
            -- its FG and BG candidates are both gone.
            sweep.focus=cursor
            if punchNear() then
                task.wait(0.04)
                continue
            end
            local needed=workAt(cursor,bandTop)
                or workAt(cursor,math.min(world.h-1,bandTop+1))
            if not needed and px==cursor then
                cursor+=direction
                sweep.waitingX=nil
                task.wait(0.04)
                continue
            end
            if sweep.waitingX~=cursor then
                sweep.waitingX=cursor
                sweep.waitingAt=os.clock()
                sweep.navFailures=0
            end
            local waited=os.clock()-sweep.waitingAt
            local goalX,goalY=nil,nil
            local goalScore=math.huge
            -- Choose the closest supported punch stand for this live target.
            for tx=math.max(0,cursor-2),math.min(world.w-1,cursor+2) do
                for y=math.max(1,math.min(bandTop-2,math.floor(body.y-0.475)-1)),
                    math.min(world.h-2,math.max(bandTop+2,math.floor(body.y-0.475)+1)) do
                    if builderWalkable(tx,y) and _CHLHelpers.canBuild(tx,y)
                        and _CHLHelpers.tileAt("fg",tx,y-1)==0
                        and (tx~=px or math.floor(body.y-0.475)~=y)
                        and needed and _CHLHelpers.inRange(
                            {x=tx+0.5,y=y+0.999},needed.x,needed.y) then
                        local score=(tx+0.5-body.x)^2+
                            (y-math.floor(body.y-0.475))^2
                        if score<goalScore then goalX,goalY,goalScore=tx,y,score end
                    end
                end
            end
            if not goalX then
                if needed and waited>1.2 then
                    if sweep.recover() then task.wait(0.1);continue end
                    stop("Clear World: tile di X"..cursor.." Y"..
                        needed.y.." masih ada, tidak ada pijakan aman | band tidak dilewati")
                    break
                end
                if not needed then
                    -- Already empty column with no standable floor: skip
                    -- only this EMPTY column; never a live FG/BG target.
                    cursor+=direction
                    sweep.waitingX=nil
                end
                task.wait(0.12)
                continue
            end
            sweep.lavaBusy=true
            local lavaHandled=interceptLava(goalX,goalY)
            sweep.lavaBusy=false
            if lavaHandled then
                if not live() then break end
                task.wait(0.10)
                continue
            end
            if not nav or type(nav.walk)~="function" then
                stop("Clear World: navigator unavailable");break
            end
            local ok,reached,reason=pcall(nav.walk,goalX,goalY)
            if not live() then break end
            local landed=_CHLHelpers.getState()
            if landed and not landed.dead and landed.grounded then
                local actualX=math.floor(landed.x)
                local actualY=math.floor(landed.y-0.475)
                if actualX==goalX and actualY==goalY then
                    -- NEVER set cursor from character position: the navigator
                    -- can cross multiple columns while target still exists.
                    sweep.navFailures=0
                    sweep.waitingX=nil
                    if not workAt(cursor,bandTop)
                        and not workAt(cursor,math.min(world.h-1,bandTop+1)) then
                        cursor+=direction
                    end
                else
                    sweep.navFailures+=1
                end
            else
                sweep.navFailures+=1
            end
            if sweep.navFailures>=2 then
                if sweep.recover() then
                    sweep.navFailures=0
                    task.wait(0.1)
                    continue
                end
                stop("Clear World: nav gagal X"..goalX.." | "..
                    tostring(reason or reached)..
                    " | band dipertahankan")
                break
            end
            if os.clock()-(builder.worldStatusAt or 0)>2.5 then
                builder.worldStatusAt=os.clock()
                tell("CLEAR TARGET PROGRESS | Y"..bandTop.."-"..
                    (bandTop+1).." | "..(direction==1 and "RIGHT" or "LEFT")..
                    " | broken "..cleared)
            end
            task.wait(0.06)
        end
    end


    env.ChliseHubWorldAction.start=function()
        if active then return end
        if builder.active then tell("Matikan Auto Dirt Farm dahulu");return end
        if occupied() then tell("Matikan Auto Farm/Rotation/PNB dahulu");return end
        punch=_CHLHelpers.detectNativePunch()
        if type(punch)~="function" then tell("Native punch belum ditemukan");return end
        placed,cleared=0,0
        active=true
        worldControl.sync()
        revision+=1
        local run,initialWorld=revision,world
        tell("ON Clear World")
        task.spawn(function()
            local ok,err=pcall(clearWorldLoop,run,initialWorld)
            if not ok then warn("[WORLD CLEAR ERROR]",err);stop(tostring(err)) end
        end)
    end
    worldControl.toggle=group:Toggle({
        Title="Auto Clear World",Value=false,Callback=function(value)
            if worldControl.updating then return end
            if value then env.ChliseHubWorldAction.start()
            else stop("manual") end
            worldControl.sync()
        end})
end

-- 9. CONFIG UI / DISK PERSISTENCE
--==================================================
do
    local tab=Window:Tab({Title="Config",Icon="save"})
    local group=tab:Section({Title="Save / Load",Box=true,Opened=true})

    group:Paragraph({Title="Config Path",Desc=config.Path})
    local info=group:Paragraph({Title="Status",Desc=config.Status})
    local function report()
        pcall(function() info:SetDesc(config.Status) end)
        print("[CH CONFIG]",config.Status)
    end
    group:Toggle({Title="Auto Save Config",
        Desc="Every 3 seconds, only if settings changed",
        Value=config.AutoSave,Callback=function(v)
            config.AutoSave=v
            config.save(true)
            report()
        end})
    group:Button({Title="Save Config Now",
        Callback=function() config.save(true);report() end})
    group:Button({Title="Load Config",
        Desc="Re-execute the loader to apply saved settings",
        Callback=function()
            config.Status="Re-execute the loader to reload config"
            report()
        end})
    group:Button({Title="Reset Config",
        Desc="Delete saved JSON; changes apply on next execute",
        Callback=function() config.reset();report() end})
    group:Paragraph({Title="Safety",Desc="Run Auto Farm/Rotation and PNB running toggles never auto-start after config load. Saved grids/drop points belong to their world."})
    task.spawn(function()
        task.wait(4)
        while env.ChliseHubConfig==config
            and env.ChliseHubBootGuard
            and env.ChliseHubBootGuard.version==env.ChliseHubDisplayVersion do
            if config.AutoSave and not config.Paused then
                config.save(false)
            end
            task.wait(3)
        end
    end)
end


--==================================================
-- V1.0.5 | UNIVERSAL ACTIVITY WORLD RECOVERY + ANTI-AFK
-- Server disconnect/teleport is a separate feature, not auto enabled.
-- WorldClosed event + Keep-world fallback + verified re-entry.
--==================================================
do
    -- Isolate AFK/Return locals from the already-large main chunk.
    local function initializeAutoReturnV68()
    if env.ChliseHubAfkConnection then
        pcall(function() env.ChliseHubAfkConnection:Disconnect() end)
    end
    if env.ChliseHubWorldClosedConnection then
        pcall(function() env.ChliseHubWorldClosedConnection:Disconnect() end)
    end
    env.ChliseHubAntiAfkEnabled=true
    env.ChliseHubAutoReturnEnabled=false
    env.ChliseHubReturnRevision=(env.ChliseHubReturnRevision or 0)+1
    if env.ChliseHubAutoExecuteRuntime then pcall(env.ChliseHubAutoExecuteRuntime.stop) end
    env.ChliseHubReturnMoving=false
    local vu=game:GetService("VirtualUser")
    env.ChliseHubAfkConnection=player.Idled:Connect(function(seconds)
        if not env.ChliseHubAntiAfkEnabled then return end
        local ok,err=pcall(function()
            vu:CaptureController()
            vu:ClickButton2(Vector2.new(0,0))
        end)
        if not ok then warn("[CH AFK] Failed:",err)
        else print("[CH AFK] VirtualUser triggered",math.floor(tonumber(seconds) or 0)) end
    end)

    -- v1.0.174 GAME-SIDE ANTI-AFK. Roblox's Idled kick is handled above,
    -- but Growblox itself can disconnect a player whose CHARACTER has not
    -- physically moved for a while -- e.g. the 2-3 minute standing PNB drop
    -- at the Break point, where the avatar stays on one tile. VirtualUser
    -- does NOT satisfy that: the server watches real character movement.
    -- So when the root has not moved for a gap, nudge one real jump.
    env.ChliseHubGameAntiAfk = env.ChliseHubGameAntiAfk~=false
    task.spawn(function()
        local lastPos,lastMove=nil,os.clock()
        while env.ChliseHubAfkConnection do
            task.wait(5)
            if env.ChliseHubGameAntiAfk and env.ChliseHubAntiAfkEnabled then
                local char=player.Character
                local hrp=char and char:FindFirstChild("HumanoidRootPart")
                local hum=char and char:FindFirstChildOfClass("Humanoid")
                if hrp and hum then
                    local p=hrp.Position
                    if lastPos and (p-lastPos).Magnitude>1 then lastMove=os.clock() end
                    lastPos=p
                    local idleFor=os.clock()-lastMove
                    local gap=tonumber(env.ChliseHubGameAntiAfkSec) or 45
                    if idleFor>=gap then
                        pcall(function() hum.Jump=true end)
                        lastMove=os.clock()
                        print("[CH AFK] game anti-afk jump | diam",math.floor(idleFor),"s")
                    end
                end
            end
        end
    end)

    local tab=Window:Tab({Title="Anti AFK",Icon="rotate-ccw"})
    local sec=tab:Section({Title="Koneksi & Aktivitas",Box=true,Opened=true})
    sec:Toggle({Title="Anti AFK",Value=true,
        Desc="Roblox Idled -> VirtualUser; no heavy polling",
        Callback=function(v) env.ChliseHubAntiAfkEnabled=v end})
    sec:Toggle({Title="Anti AFK Game (lompat saat diam)",Value=true,
        Desc="Lompat kecil kalau karakter diam > 45s (fase PNB) -> hindari kick AFK server game",
        Callback=function(v) env.ChliseHubGameAntiAfk=v end})
    print("[CH AFK] Anti AFK ready | Auto Return/Execute tersedia di Premium")
    end -- initializeAutoReturnV68
    initializeAutoReturnV68()
end

--==================================================
--==================================================


-- Box worker shares native permissions, punch and the existing bounded navigator.
do
    local policy=(function()
local P={}
function P.lock(world,db,point)
    if type(point)~='table' or type(point.x)~='number' or type(point.y)~='number'
        or point.x%1~=0 or point.y%1~=0 or point.x<0 or point.y<0
        or point.x>=world.w or point.y>=world.h then return nil end
    local row=world.fg[point.y]
    local item=db[row and row[point.x]]
    if not item or tostring(item.name):lower()~='huge lock' then return nil end
    local areas=world.areas
    if not areas or type(areas.lockAt)~='function' or type(areas.holder)~='function' then return nil end
    local ok,record=pcall(areas.lockAt,point.x,point.y)
    if ok and type(record)=='table' and record.x==point.x and record.y==point.y then return record end
end
function P.nearest(world,db,state)
    if not state then return nil end
    local best,distance=nil,36
    local y=state.y-.475
    for ty=math.max(0,math.floor(y)-6),math.min(world.h-1,math.floor(y)+6) do
        for tx=math.max(0,math.floor(state.x)-6),math.min(world.w-1,math.floor(state.x)+6) do
            local d=(tx+.5-state.x)^2+(ty+.5-y)^2
            if d<distance then
                local record=P.lock(world,db,{x=tx,y=ty})
                if record then best={x=tx,y=ty};distance=d end
            end
        end
    end
    return best
end
function P.current(world,db,region)
    local record=P.lock(world,db,region.hl)
    return record~=nil and record.owner==region.owner
end
function P.contains(world,region,x,y)
    if x<0 or y<0 or x>=world.w or y>=world.h then return false end
    local ok,record=pcall(world.areas.holder,x,y)
    return ok and type(record)=='table' and record.x==region.hl.x
        and record.y==region.hl.y and record.owner==region.owner
end
function P.region(world,db,point)
    local record=P.lock(world,db,point)
    if not record then return nil end
    local r={hl={x=point.x,y=point.y},owner=record.owner,count=0,
        minX=point.x,maxX=point.x,minY=point.y,maxY=point.y}
    for y=0,world.h-1 do
        for x=0,world.w-1 do
            if P.contains(world,r,x,y) then
                r.count+=1
                r.minX=math.min(r.minX,x);r.maxX=math.max(r.maxX,x)
                r.minY=math.min(r.minY,y);r.maxY=math.max(r.maxY,y)
            end
        end
    end
    r.workMinX,r.workMaxX,r.workMinY,r.workMaxY=r.minX,r.maxX,r.minY,r.maxY
    -- Air is not covered when Ignore Air is enabled; leave room to stand beside the work.
    r.minX=math.max(0,r.minX-3);r.maxX=math.min(world.w-1,r.maxX+3)
    r.minY=math.max(0,r.minY-3);r.maxY=math.min(world.h-2,r.maxY+3)
    return r
end
function P.inside(b,x,y)
    return b and x>=b.minX and x<=b.maxX and y>=b.minY and y<=b.maxY
end
function P.breakable(v)
    return type(v)=='table' and not (v.lock or v.area or v.guildLock or v.vend
        or v.display or v.checkpoint)
        and (v.kind=='seed' or (tonumber(v.hits) or 0)>0)
end
function P.target(world,db,x,y)
    local id=world.fg[y] and world.fg[y][x]
    if id~=0 then
        if P.breakable(db[id]) then return id,'fg',db[id] end
        return nil
    end
    id=world.bg and world.bg[y] and world.bg[y][x]
    if P.breakable(db[id]) then return id,'bg',db[id] end
end
function P.allowed(world,x,y,item)
    if type(world.builderOk)~='function' then return false end
    local ok,allowed=pcall(function()
        return (item.publicBreak==true or (world.areas and type(world.areas.mayBuild)=='function'
            and world.areas.mayBuild(world.lock,x,y)==true)) and world.builderOk(x,y,false)==true
    end)
    return ok and allowed==true
end
function P.nextBox(world,db,state,visited)
    if not state then return nil end
    local candidates={}
    for y=0,world.h-1 do
        for x=0,world.w-1 do
            local id=world.fg[y] and world.fg[y][x]
            local item=db[id]
            if item and tostring(item.name):lower()=='huge lock' and not visited[y*world.w+x] then
                local point={x=x,y=y}
                local region=P.region(world,db,point)
                local bottom,distance=nil,math.huge
                if region then
                    for ty=region.workMaxY,region.workMinY,-1 do
                        for tx=region.workMinX,region.workMaxX do
                            local id=P.target(world,db,tx,ty)
                            local block=db[id]
                            local spawn=rawget(world,'spawn')
                            if not (spawn and spawn.X==tx and spawn.Y==ty) and P.contains(world,region,tx,ty)
                                and P.breakable(block) and P.allowed(world,tx,ty,block) then
                                bottom=math.max(bottom or ty,ty)
                                distance=math.min(distance,(tx+.5-state.x)^2+(ty+.5-(state.y-.475))^2)
                            end
                        end
                    end
                end
                if bottom then
                    candidates[#candidates+1]={point=point,region=region,bottom=bottom,
                        distance=distance}
                else
                    visited[y*world.w+x]=true
                end
            end
        end
    end
    table.sort(candidates,function(a,b)
        if a.distance~=b.distance then return a.distance<b.distance end
        if a.point.y~=b.point.y then return a.point.y>b.point.y end
        return a.point.x<b.point.x
    end)
    local first=candidates[1]
    if first then return first.point,first.region end
end
function P.punchRange(physics)
    local ui=physics and physics.invUI
    if ui and type(ui.punchRange)=='function' then
        local ok,value=pcall(ui.punchRange)
        if ok and type(value)=='number' and value>0 and value<math.huge then return value end
    end
    return 2.5
end
function P.inReach(s,x,y,range,height)
    return s and math.abs(x+.5-s.x)<=range
        and math.abs(y+.5-(s.y-height/2))<=range
end
function P.pickReachable(candidates,row,ready,mode,cursor,focus,width)
    local nearest,held,first,nextTile
    local firstKey,nextKey=math.huge,math.huge
    for _,t in ipairs(candidates) do
        do
            local key=t.y*width+t.x
            if not nearest or t.distance<nearest.distance then nearest=t end
            if focus and t.x==focus.x and t.y==focus.y and t.id==focus.id and t.layer==focus.layer then held=t end
            if key<firstKey then first=t;firstKey=key end
            if cursor and key>cursor and key<nextKey then nextTile=t;nextKey=key end
        end
    end
    if mode=='Bergantian' and cursor then return nextTile or first end
    return held or nearest
end
function P.workLane(s,bounds,stand)
    if not s or not s.grounded then return nil end
    local x,y=math.floor(s.x),math.floor(s.y-.475)
    if not P.inside(bounds,x,y) or not stand(x,y) then return nil end
    local lo,hi=x,x
    while lo>bounds.minX and stand(lo-1,y) do lo-=1 end
    while hi<bounds.maxX and stand(hi+1,y) do hi+=1 end
    return {lo=lo,hi=hi,y=y}
end
function P.onWorkLane(s,x,y,range,height,lane)
    if not lane then return false end
    local standX=math.clamp(x,lane.lo,lane.hi)
    return P.inReach({x=standX+.5,y=lane.y+.999},x,y,range,height)
end

function P.goals(target,targets,s,bounds,range,height,stand,working)
    local goals,seen={},{}
    local radius=math.ceil(range)
    for y=math.max(bounds.minY,target.y-radius),math.min(bounds.maxY,target.y+radius) do
        for x=math.max(bounds.minX,target.x-radius),math.min(bounds.maxX,target.x+radius) do
            if stand(x,y) and P.inReach({x=x+.5,y=y+.999},target.x,target.y,range,height) then
                local gx=x
                if working and math.abs(y+.999-s.y)<.15 and math.abs(gx+.5-s.x)>7
                    and P.inside(bounds,math.floor(s.x),math.floor(s.y-.475)) then
                    gx=math.floor(s.x)+(gx+.5>s.x and 7 or -7)
                end
                local key=y..':'..gx
                if not seen[key] and stand(gx,y) then
                    seen[key]=true
                    local coverage=0
                    local point={x=gx+.5,y=y+.999}
                    for _,t in ipairs(targets) do
                        if P.inReach(point,t.x,t.y,range,height) then coverage+=1 end
                    end
                    local dx,dy=math.abs(point.x-s.x),math.abs(point.y-s.y)
                    if dx>.15 or dy>.15 then
                        local inside=bounds.workMinX and gx>=bounds.workMinX and gx<=bounds.workMaxX
                            and y>=bounds.workMinY and y<=bounds.workMaxY
                        table.insert(goals,{x=gx,y=y,sameRow=math.abs(point.y-s.y)<.15,
                            score=(inside and 5000 or 0)-coverage*100+dy*3+math.abs(7-dx)})
                    end
                end
            end
        end
    end
    table.sort(goals,function(a,b)
        if a.sameRow~=b.sameRow then return a.sameRow end
        if a.score~=b.score then return a.score<b.score end
        if a.y~=b.y then return a.y>b.y end
        return a.x<b.x
    end)
    return goals
end
return P

    end)()
    local mount=(function()
return function(d,P)
    local task=d.task or task
    local env,H,world,db,config=d.env,d.H,d.world,d.db,d.config
    local old=env.ChliseHubWorkerRuntime
    if old and old.cleanupKeybind then old.cleanupKeybind() end
    if old and old.stop then old.stop('reload') end
    config.PNB=config.PNB or {}
    local minBreak=d.minBreak or 140
    local r={active=false,revision=0,cleared=0,
        breakSpeed=math.clamp(math.floor(tonumber(config.PNB.workerBreakSpeed)
            or tonumber(config.PNB.breakSpeed) or 140),minBreak,500)}
    config.PNB.workerBreakSpeed=r.breakSpeed
    r.breakMode=config.PNB.workerBreakMode=='Bergantian' and 'Bergantian' or 'Selesaikan per tile'
    config.PNB.workerBreakMode=r.breakMode
    env.ChliseHubWorkerRuntime=r
        local en=config.Language=='en'
    local function tr(id,english) return en and english or id end
    local tab=d.Window:Tab({Title=tr('Pekerja','Worker'),Icon='pickaxe'})
    local group=tab:Section({Title='Worker',Box=true,Opened=true})
    local selected=group:Paragraph({Title=tr('Huge Lock terdeteksi','Detected Huge Lock'),Desc=''})
    local status,toggle,syncing,navOwned=nil,nil,false,false
    local lastReport,lastReportAt=nil,0
    local message=tr('OFF | Otomatis semua box HL yang boleh di-break.','OFF | Automatically clears all permitted HL boxes.')
    local function name() return tostring(rawget(world,'name') or '') end
    local function report(text)
        message=text
        if status then status:SetDesc(text) end
        if text~=lastReport and (not r.active or os.clock()-lastReportAt>2) then
            print('[CH WORKER]',text);lastReport=text;lastReportAt=os.clock()
        end
    end
    local function update()
        local hl=r.detectedHL or P.nearest(world,db,H.getState())
        local label=hl and ('X'..hl.x..' Y'..hl.y) or '-'
        selected:SetDesc(name()..' | HL: '..label..' | '..
            tr('Hanya block yang dilindungi HL ini. Lock tetap utuh.',
                'Only blocks protected by this HL. The lock stays intact.'))
    end
    function r.stop(reason)
        local was=r.active
        r.active=false;r.revision+=1
        if navOwned then
            navOwned=false
            local nav=env.ChliseHubWorldBuilderNav
            if nav and nav.cancel then pcall(nav.cancel) end
        end
        if toggle then syncing=true;pcall(function() toggle:Set(false) end);syncing=false end
        if H.activities then H.activities.finish('worker',reason) end
        if was or reason then report('OFF | '..tostring(reason or 'manual')) end
    end
    function r.running() return r.active end
    local function bodyInside(bounds)
        local s=H.getState()
        return s and not s.dead and s.active~=false
            and P.inside(bounds,math.floor(s.x),math.floor(s.y-0.475)),s
    end
    local function occupied()
        if H.worldPickerVisible() or d.paused() then return true,'paused' end
        for id,a in pairs(H.activities and H.activities.adapters or {}) do
            if id~='worker' and not (navOwned and (id=='drop' or id=='farm'))
                and a.running and a.running() then return true,id end
        end
        return false
    end
    local function start()
        if r.active then return end
        local visited={}
        local point,bounds=P.nextBox(world,db,H.getState(),visited)
        if not bounds then r.stop(tr('Tidak ada box HL dengan block yang boleh di-break.','No HL boxes with permitted blocks to break.'));return end
        r.detectedHL=point;update()
        if occupied() or env.ChliseHubMovementOwner then
            r.stop(tr('Matikan otomatisasi lain dahulu.','Turn off other automation first.'));return
        end
        local punch=H.detectNativePunch()
        local nav=env.ChliseHubWorldBuilderNav
        if type(punch)~='function' or not nav or type(nav.walk)~='function' or (nav.busy and nav.busy()) then
            r.stop(tr('Punch/navigator belum tersedia.','Punch/navigation unavailable.'));return
        end
        r.active=true;r.revision+=1;r.cleared=0;r.completedBoxes=0;r.skippedBoxes=0
        r.breakCursor=nil;r.breakFocus=nil
        local run,fg,key=r.revision,world.fg,name()
        local function live()
            return r.active and r.revision==run and env.ChliseHubWorkerRuntime==r
                and world.fg==fg and name()==key and not H.worldPickerVisible()
                and P.current(world,db,bounds)
        end
        local function valid(x,y)
            if not P.inside(bounds,x,y) or not P.contains(world,bounds,x,y) then return nil end
            local spawn=rawget(world,'spawn')
            if spawn and spawn.X==x and spawn.Y==y then return nil end
            local id,layer,item=P.target(world,db,x,y)
            if not id then return nil end
            return id,P.allowed(world,x,y,item),layer
        end
        local function reach(s,x,y)
            local physics=env.ChliseHubDirectPhysics
            return P.inReach(s,x,y,P.punchRange(physics),physics and physics.H or .95)
        end
        local function stand(x,y)
            if not P.inside(bounds,x,y) then return false end
            local here=db[H.tileAt('fg',x,y)]
            local floor=db[H.tileAt('fg',x,y+1)]
            local open=H.farmPassable and H.farmPassable(x,y)
            if open==nil then open=not here or (not here.solid and not here.deadly and not here.hurts and not here.laser) end
            return open and floor and (floor.solid or floor.platform)
                and not floor.deadly and not floor.hurts and not floor.laser
        end
        report(tr('ON | Membersihkan cakupan Huge Lock','ON | Clearing Huge Lock coverage'))
        task.spawn(function()
            local ok,err=pcall(function()
                local attempts,blocked={},{}
                local stationReady=false
                local function advance(skipped)
                    visited[point.y*world.w+point.x]=true
                    if skipped then r.skippedBoxes+=1 else r.completedBoxes+=1 end
                    local nextPoint,nextBounds=P.nextBox(world,db,H.getState(),visited)
                    if not nextBounds then
                        r.stop(tr('Selesai | Box bersih: ','Done | Boxes cleared: ')..r.completedBoxes
                            ..tr(' | Belum selesai: ',' | Unfinished: ')..r.skippedBoxes
                            ..(r.skippedBoxes>0 and r.lastNavigationReason and (' | '..r.lastNavigationReason) or ''))
                        return false
                    end
                    point,bounds=nextPoint,nextBounds
                    stationReady=false;r.breakCursor=nil;r.breakFocus=nil
                    r.detectedHL=point;update();table.clear(attempts);table.clear(blocked)
                    report(tr('ON | Menuju HL ','ON | Going to HL ')..'X'..point.x..' Y'..point.y)
                    return true
                end
                while live() do
                    if d.paused() then task.wait(.1);continue end
                    if occupied() then r.stop(tr('Aktivitas lain dimulai.','Another activity started.'));return end
                    local inside,s=bodyInside(bounds)
                    if not s or s.dead or s.active==false then r.stop(tr('Karakter tidak siap/mati.','Character unavailable or dead.'));return end
                    local remaining,denied,target,near=0,0,nil,nil
                    local targets={}
                    local workRow=nil
                    local targetScore=math.huge
                    local targetOnFloor=false
                    local physics=env.ChliseHubDirectPhysics
                    local range,height=P.punchRange(physics),physics and physics.H or .95
                    local lane=P.workLane(s,bounds,stand)
                    local reachable={}
                    for y=bounds.minY,bounds.maxY do
                        for x=bounds.minX,bounds.maxX do
                            local id,allowed,layer=valid(x,y)
                            if id then
                                if not allowed then denied+=1 else
                                    remaining+=1
                                    targets[#targets+1]={x=x,y=y}
                                    local score=(x+.5-s.x)^2+(y+.5-(s.y-.475))^2
                                    if reach(s,x,y) then
                                        reachable[#reachable+1]={x=x,y=y,id=id,layer=layer,distance=score}
                                    end
                                    local sameFloor=P.onWorkLane(s,x,y,range,height,lane)
                                    if not blocked[y*world.w+x] and (not target
                                        or (sameFloor and not targetOnFloor)
                                        or (sameFloor==targetOnFloor and score<targetScore)) then
                                        target={x=x,y=y,id=id};targetScore=score
                                        targetOnFloor=sameFloor
                                    end
                                end
                            end
                        end
                    end
                    if not live() then return end
                    workRow=target and target.y or nil
                    near=P.pickReachable(reachable,workRow,stationReady,r.breakMode,r.breakCursor,r.breakFocus,world.w)
                    if remaining==0 then
                        if not advance(denied>0) then return end
                        continue
                    end
                    report('ON | '..tr('Baris ','Row ')..tostring(workRow)..' | '..tr('Hancur ','Cleared ')..r.cleared..' | '..tr('Sisa ','Remaining ')..remaining..' | '..tr('Tanpa izin ','Denied ')..denied)
                    if near then
                        local id,allowed,layer=valid(near.x,near.y)
                        local current=H.getState()
                        if live() and current and not current.dead and id==near.id and layer==near.layer and allowed and reach(current,near.x,near.y) then
                            local index=near.y*world.w+near.x
                            local count=attempts[index]
                            if not count or count.id~=id or count.layer~=layer then count={id=id,layer=layer,n=0};attempts[index]=count end
                            count.n+=1
                            if count.n>math.max(40,(tonumber(db[id].hits) or 20)*4) then
                                r.stop(tr('Break tidak terkonfirmasi di ','Break unconfirmed at ')..'X'..near.x..' Y'..near.y);return
                            end
                            if not P.current(world,db,bounds) or not P.contains(world,bounds,near.x,near.y) then
                                r.stop(tr('Cakupan HL berubah; worker dihentikan.','HL coverage changed; worker stopped.'));return
                            end
                            stationReady=true
                            local hit,why=H.punchVisual(punch,near.x,near.y)
                            if not hit then error(why) end
                            r.breakCursor=index;r.breakFocus={x=near.x,y=near.y,id=id,layer=layer}
                            task.wait(r.breakSpeed/1000)
                            if not live() then return end
                            if H.tileAt(layer,near.x,near.y)~=id then
                                r.cleared+=1;attempts[index]=nil;table.clear(blocked)
                            end
                        end
                    else
                        if not target then
                            report(tr('Box belum selesai; target tidak terjangkau: Y','Box unfinished; target unreachable: Y')..tostring(workRow))
                            if not advance(true) then return end
                            continue
                        end
                        local physics=env.ChliseHubDirectPhysics
                        local goals=P.goals(target,targets,s,bounds,P.punchRange(physics),
                            physics and physics.H or .95,stand,stationReady)
                        local reached=false
                        for i=1,#goals do
                            if not live() then return end
                            local g=goals[i]
                            local travelBounds=inside and bounds or {minX=0,maxX=world.w-1,minY=0,maxY=world.h-2}
                            stationReady=false;r.breakCursor=nil;r.breakFocus=nil
                            navOwned=true
                            local moved,why=nav.walk(g.x,g.y,true,function()
                                if not live() then r.lastNavigationReason='worker cancelled';return false end
                                local busy,owner=occupied()
                                if busy then r.lastNavigationReason='activity: '..tostring(owner);return false end
                                if inside and not bodyInside(bounds) then r.lastNavigationReason='outside worker bounds';return false end
                                return true
                            end,{bounds=travelBounds,live=live,workerExterior=true,nativeJump=true})
                            navOwned=false
                            if not live() then return end
                            local insideNow,current=bodyInside(bounds)
                            if not insideNow and (inside or moved) then r.stop(tr('Gerakan keluar batas dibatalkan.','Movement outside bounds cancelled.'));return end
                            if moved and (reach(current,target.x,target.y)
                                or math.abs(current.x-s.x)>.25 or math.abs(current.y-s.y)>.25) then
                                reached=true;break
                            end
                            if why and why~='build pending' then r.lastNavigationReason=tostring(why) end
                        end
                        if not reached then
                            blocked[target.y*world.w+target.x]=true
                            local p=env.ChliseHubDirectPhysics
                            local cap=H.workerJump.capability(p,db,{JUMP=19.8997487421324,GRAV=55})
                            r.lastNavigationReason=tr('Jalur buntu ke ','No native route to ')..'X'..target.x..' Y'..target.y
                                ..tr(' | Batas naik ',' | Maximum rise ')..string.format('%.1f',cap.rise)
                                ..tr(' tile | Lompatan udara ',' tiles | Air jumps ')..cap.air
                                ..tr(' | Periksa tembok/pijakan atau gunakan wings.',' | Check walls/footing or equip wings.')
                            report(r.lastNavigationReason)
                        end
                    end
                    task.wait(.04)
                end
                if r.active and r.revision==run then r.stop(tr('World berubah; worker dihentikan.','World changed; worker stopped.')) end
            end)
            if not ok and r.revision==run then r.stop(tostring(err))
            elseif r.active and r.revision==run and not live() then
                r.stop(tr('World berubah; worker dihentikan.','World changed; worker stopped.'))
            end
        end)
    end
    local finishLabel=tr('Selesaikan per tile','Finish each tile')
    local alternateLabel=tr('Bergantian','Alternate')
    group:Dropdown({Title=tr('Mode Break','Break Mode'),Values={finishLabel,alternateLabel},
        Value=r.breakMode=='Bergantian' and alternateLabel or finishLabel,
        Callback=function(value)
            if type(value)=='table' then value=value.Value or value[1] end
            r.breakMode=value==alternateLabel and 'Bergantian' or 'Selesaikan per tile'
            config.PNB.workerBreakMode=r.breakMode;r.breakCursor=nil;r.breakFocus=nil
        end})
    group:Slider({Title=tr('Speed Break (ms)','Break Speed (ms)'),
        Desc=tr('Jeda antar pukulan Worker.','Interval between Worker punches.'),
        Value={Min=minBreak,Max=500,Default=r.breakSpeed},Step=1,
        Callback=function(v)
            r.breakSpeed=math.clamp(math.floor(tonumber(v) or 140),minBreak,500)
            config.PNB.workerBreakSpeed=r.breakSpeed
        end})
    local shortcut
    local function shortcutDesc()
        return shortcut and tr('Tekan ','Press ')..shortcut.name()..tr(' untuk ON/OFF Worker.',' to toggle Worker.') or nil
    end
    if game.GameId==10773501077 then
        local makeShortcut=(function()
return function(group,cfg,keys,save,tr,report,changed)
 local function resolve(value)
  if type(value)~='string' then return nil end
  value=value:match('^%s*(.-)%s*$'):lower()
  for _,key in ipairs(keys)do
   if key.Name~='Unknown' and key.Name:lower()==value then return key end
  end
 end
 local current=resolve(cfg.workerShortcut)or resolve('K')
 assert(current,'Default Worker shortcut is unavailable')
 cfg.workerShortcut=current.Name
 local control
 control=group:Input({Title=tr('Shortcut Worker','Worker Shortcut'),Value=current.Name,
  Desc=tr('Satu tombol, contoh: K, J, F6.','One key, for example: K, J, F6.'),
  Callback=function(value)
   local key=resolve(value)
   if not key then report(tr('Shortcut tidak valid. Tombol aktif: ','Invalid shortcut. Current key: ')..current.Name);return end
   current=key;cfg.workerShortcut=key.Name
   changed(key.Name)
   local ok,why=save()
   if ok==false then report(tr('Shortcut aktif, tetapi belum tersimpan: ','Shortcut active, but not saved: ')..tostring(why));return end
   report(tr('Shortcut Worker disimpan: ','Worker shortcut saved: ')..key.Name)
  end})
 return {key=function()return current end,name=function()return current.Name end,control=control}
end

        end)()
        shortcut=makeShortcut(group,config.PNB,Enum.KeyCode:GetEnumItems(),
            function()return config.save(true)end,tr,report,function()
                if toggle and toggle.SetDesc then toggle:SetDesc(shortcutDesc()) end
            end)
    end
    local function addToggle(settings)
        if H.activities then return H.activities.toggle('worker',group,settings,function()return syncing end) end
        return group:Toggle(settings)
    end
    toggle=addToggle({Title=tr('Auto Pekerja','Auto Worker'),
        Desc=shortcutDesc(),
        Value=false,Callback=function(v)
        if syncing then return end
        if v then start() else r.stop('manual') end
    end})
    status=group:Paragraph({Title=tr('Status Pekerja','Worker Status'),Desc=message})
    if type(H.statusAfter)=='function' then H.statusAfter(status,toggle) end
    if H.activities then H.activities.adapters.worker={running=r.running,stop=r.stop,start=function()start();return r.active end} end
    r.controls={toggle=toggle,status=status,shortcut=shortcut and shortcut.control};r.start=start;r.update=update
    if game.GameId==10773501077 then
        local bind=(function()
return function(input,getKey,gui,r,toggle)
 local keyConnection,destroyConnection
 local function cleanup()
  if keyConnection then keyConnection:Disconnect();keyConnection=nil end
  if destroyConnection then destroyConnection:Disconnect();destroyConnection=nil end
 end
 keyConnection=input.InputBegan:Connect(function(event,processed)
  if processed or event.KeyCode~=getKey() or input:GetFocusedTextBox() then return end
  toggle:Set(not r.active)
 end)
 destroyConnection=gui.Destroying:Connect(cleanup)
 return cleanup
end
        end)()
        r.cleanupKeybind=bind(game:GetService('UserInputService'),shortcut.key,d.Window.Gui,r,toggle)
    end
    update()
    return r
end

    end)()
    local workerOk,workerErr=pcall(mount,{env=env,H=_CHLHelpers,world=world,db=db,config=config,Window=Window,minBreak=140,
        delay=function() return breakSpeed/1000 end,
        paused=function() return running or breakRunning or dropPause or guardPaused
            or (refs.eventBusy and refs.eventBusy()) end},policy)
    if not workerOk then
        warn("[CH WORKER] Startup:",workerErr)
        local t=Window.Tabs and Window.Tabs.Worker
        if t then
            pcall(function() if t.Row then t.Row:Destroy() end if t.Page then t.Page:Destroy() end end)
            Window.Tabs.Worker=nil
        end
    end
end

do
    local createChat=(function()
return function(d)
    local env,config=d.env,d.config
    local task=d.task or task
    local now=d.now or os.clock
    local old=env.ChliseHubChatRuntime
    if old and old.stop then old.stop('reload') end
    config.Chat=type(config.Chat)=='table' and config.Chat or {}
    local cfg=config.Chat
    cfg.message=type(cfg.message)=='string' and cfg.message or ''
    cfg.interval=math.clamp(math.floor(tonumber(cfg.interval) or 10),1,10)
    local lock=env.ChliseHubChatSendLock or {busy=false}
    env.ChliseHubChatSendLock=lock
    local r={active=false,revision=0,sent=0,status='OFF'}
    env.ChliseHubChatRuntime=r
    local function tr(id,en) return config.Language=='en' and en or id end
    local tab=d.Window:Tab({Title='Auto Chat',Icon='message-circle'})
    local group=tab:Section({Title='Auto Chat',Box=true,Opened=true})
    local toggle,status,syncing
    local function report(text)
        if r.status==text then return end
        r.status=text
        if status then status:SetDesc(text) end
    end
    local function message()
        local text=cfg.message:gsub('[\r\n\t]',' '):match('^%s*(.-)%s*$')
        if text=='' then return nil,tr('Isi pesan dahulu.','Enter a message first.') end
        if #text>120 then return nil,tr('Pesan terlalu panjang untuk chat game.','Message exceeds the game chat limit.') end
        if text:sub(1,1)=='/' then return nil,tr('Gunakan pesan chat biasa.','Use an ordinary chat message.') end
        return text
    end
    function r.stop(reason)
        r.active=false;r.revision+=1;r.target=nil;r.nextAt=nil
        if toggle then syncing=true;toggle:Set(false);syncing=false end
        report('OFF'..(reason and (' | '..tostring(reason)) or ''))
    end
    function r.step()
        if not r.active or env.ChliseHubChatRuntime~=r then return end
        local text,why=message()
        if not text then r.stop(why);return end
        if lock.busy then report(tr('Menunggu pengiriman sebelumnya.','Waiting for the previous send.'));return end
        local target,reason=d.target()
        if not target then
            r.target=nil;r.nextAt=nil
            report(tr('Menunggu | ','Waiting | ')..tostring(reason or 'world'))
            return
        end
        local clock=now()
        if r.target~=target.channel or r.world~=target.world then
            r.target=target.channel;r.world=target.world;r.nextAt=r.firstSend and clock or clock+cfg.interval
            r.lastError=nil
        end
        if clock<(r.nextAt or 0) then
            report('ON | '..target.world..' | '..tr('Berikutnya ','Next in ')..math.ceil(r.nextAt-clock)..'s'
                ..' | '..tr('Terkirim ','Sent ')..r.sent..(r.lastError and (' | '..r.lastError) or ''))
            return
        end
        local revision=r.revision
        local token={}
        r.firstSend=false
        lock.busy=true;lock.owner=token
        report(tr('Mengirim...','Sending...'))
        local ok,sent,err=pcall(d.send,target,text)
        if lock.owner==token then lock.busy=false;lock.owner=nil end
        if not r.active or r.revision~=revision or env.ChliseHubChatRuntime~=r then return end
        r.nextAt=now()+cfg.interval
        if not ok or sent~=true then
            r.nextAt=now()+math.max(30,cfg.interval)
            r.lastError=tostring(ok and err or sent):sub(1,120)
            report(tr('Gagal kirim | ','Send failed | ')..r.lastError)
        else
            r.lastError=nil
            r.sent+=1
            report('ON | '..target.world..' | '..tr('Terkirim ','Sent ')..r.sent)
        end
    end
    function r.start()
        if r.active then return true end
        local text,why=message()
        if not text then r.stop(why);return false end
        if lock.busy then r.stop(tr('Menunggu pengiriman sebelumnya.','Waiting for the previous send.'));return false end
        r.active=true;r.revision+=1;r.sent=0;r.target=nil;r.nextAt=nil;r.lastError=nil
        r.firstSend=true
        if toggle then syncing=true;toggle:Set(true);syncing=false end
        local run=r.revision
        local ok,err=pcall(r.step)
        if not ok then r.stop(tostring(err));return false end
        task.spawn(function()
            while r.active and r.revision==run and env.ChliseHubChatRuntime==r do
                task.wait(.25)
                if not r.active or r.revision~=run then break end
                local ok,err=pcall(r.step)
                if not ok then r.stop(tostring(err));break end
            end
        end)
        return r.active
    end
    local input=group:Input({Title=tr('Pesan','Message'),Value=cfg.message,
        Placeholder=tr('Tulis pesan chat','Enter a chat message'),
        Callback=function(value)
            cfg.message=tostring(value or ''):gsub('[\r\n\t]',' '):match('^%s*(.-)%s*$')
            if r.active then r.nextAt=now()+cfg.interval end
        end})
    local interval=group:Slider({Title=tr('Jeda Chat (detik)','Chat Interval (seconds)'),
        Value={Min=1,Max=10,Default=cfg.interval},Step=1,
        Callback=function(value)
            cfg.interval=math.clamp(math.floor(tonumber(value) or 10),1,10)
            if r.active then r.nextAt=now()+cfg.interval end
        end})
    toggle=group:Toggle({Title='Auto Chat',Value=false,Callback=function(value)
        if syncing then return end
        if value then r.start() else r.stop() end
    end})
    status=group:Paragraph({Title='Status Auto Chat',Desc=r.status})
    if d.statusAfter then d.statusAfter(status,toggle) end
    r.controls={message=input,interval=interval,toggle=toggle,status=status}
    return r
end
    end)()
    local createAdapter=(function()
return function(d)
    local successStatus=d.successStatus or Enum.TextChatMessageStatus.Success
    local sendingStatus=d.sendingStatus or Enum.TextChatMessageStatus.Sending
    local now=d.now or os.clock
    local wait=d.wait or task.wait
    return {
        target=function()
            local world=d.refs.world
            local name=world and tostring(world.name or '') or ''
            if d.config.Paused or name=='' or not world.fg or d.H.worldPickerVisible() then
                return nil,'World loading'
            end
            local state=d.H.getState()
            if not state or state.dead or state.active==false then return nil,'Player unavailable' end
            for _,attribute in ipairs({'MutedUntil','TapedUntil'}) do
                local untilAt=d.player:GetAttribute(attribute)
                if type(untilAt)=='number' and untilAt>os.time() then return nil,attribute end
            end
            local channels=d.chatService:FindFirstChild('WorldChannels')
            local channel=channels and channels:FindFirstChild(name)
            if not channel or not channel:IsA('TextChannel') then return nil,'World chat unavailable' end
            return {world=name,channel=channel}
        end,
        send=function(target,text)
            local receipts={}
            local connection=d.chatService.MessageReceived:Connect(function(message)
                if message.TextChannel==target.channel and message.TextSource
                    and message.TextSource.UserId==d.player.UserId and message.MessageId then
                    receipts[message.MessageId]=message
                end
            end)
            local ok,message=pcall(target.channel.SendAsync,target.channel,text)
            if ok and message and message.Status==sendingStatus then
                local deadline=now()+6
                while now()<deadline do
                    local receipt=receipts[message.MessageId]
                    if receipt and receipt.Status~=sendingStatus then message=receipt;break end
                    if message.Status~=sendingStatus then break end
                    wait(.05)
                end
            end
            connection:Disconnect()
            if not ok then return false,tostring(message) end
            if message and message.Status==successStatus then return true end
            if message and message.Status==sendingStatus then return false,'Chat receipt timed out' end
            return false,message and tostring(message.Status) or 'No chat receipt'
        end,
    }
end
    end)()
    local adapter=createAdapter({refs=refs,H=_CHLHelpers,config=config,player=player,
        chatService=game:GetService('TextChatService')})
    createChat({env=env,config=config,Window=Window,target=adapter.target,send=adapter.send,
        statusAfter=_CHLHelpers.statusAfter})
end

do
    local tab=Window:Tab({Title="Settings",Icon="settings"})
    if tab.Row then tab.Row.LayoutOrder=100000 end
    local group=tab:Section({Title="Bahasa"})
    local status=group:Paragraph({Title="Bahasa aktif",Desc=config.Language=="en" and "English" or "Bahasa Indonesia"})
    group:Dropdown({Title="Pilih Bahasa",
        Desc="Bahasa antarmuka ChliseHub. Perubahan langsung berlaku dan disimpan.",
        Values={"Bahasa Indonesia","English"},Value=config.Language=="en" and "English" or "Bahasa Indonesia",
        Callback=function(value)
            if type(value)=="table" then value=value.Value or value[1] end
            if value~="Bahasa Indonesia" and value~="English" then return end
            config.Language=value=="English" and "en" or "id"
            _CHLHelpers.locale:SetLanguage(config.Language)
            local saved=config.save(true)
            status:SetDesc(saved and "Bahasa tersimpan." or "Bahasa diterapkan; gagal menyimpan. Coba Save Config Now.")
        end})
    local display=tab:Section({Title="Tampilan"})
    display:Toggle({Title="Minimize",Value=config.StartMinimized,
        Desc="ON: hub langsung minimize saat dibuka. OFF: tampil normal. Ketuk ikon CH untuk membukanya.",
        Callback=function(value)
            config.StartMinimized=value==true
            config.save(true)
            if config.StartMinimized then Window:Close() else Window:Open() end
        end})
end

-- 10. STATUS
--==================================================

statusLabel = PlaceBox:Paragraph({
    Title = "Status Auto Place",
    Desc = "OFF | Speed: 140ms"
})

print("")
print("====================================")
print(" CHLISEHUB V68 SMART WALK + COLLECT 5x5 READY")
print("====================================")
-- Confirmed close owns only this ChliseHub session.
do
    local owner=env.ChliseHubBootGuard
    Window:OnClose(function()
        if env.ChliseHubWindow~=Window or env.ChliseHubBootGuard~=owner then return end
        if owner and owner.state=="stopped" then return end
        local failures={}
        local function cleanup(name,fn)
            if type(fn)~="function" then return end
            local ok,err=pcall(fn,"hub closed")
            if not ok then failures[#failures+1]=name..": "..tostring(err) end
        end
        if not config.Paused then cleanup("save config",function() config.save(true) end) end
        if env.ChliseHubAutoExecuteRuntime then cleanup("Auto Execute",env.ChliseHubAutoExecuteRuntime.stop) end
        config.Paused=true
        env.ChliseHubConfig=nil
        env.ChliseHubAntiAfkEnabled=false
        env.ChliseHubAutoReturnEnabled=false
        for _,name in ipairs({"ChliseHubBFGRuntime","ChliseHubWorldBuilder","ChliseHubWorldAction","ChliseHubWorkerRuntime","ChliseHubChatRuntime",
            "ChliseHubFarmRuntime","ChliseHubDropRuntime","ChliseHubNameSpoof",
            "ChliseHubGuardRuntime","ChliseHubScanRuntime","ChliseHubLanguageRuntime"}) do
            local runtime=env[name]
            if type(runtime)=="table" then cleanup(name,runtime.stop) end
        end
        local nav=env.ChliseHubWorldBuilderNav
        if type(nav)=="table" then cleanup("movement",nav.cancel) end
        cleanup("Auto Place",_CHLHelpers.stopAuto)
        cleanup("Auto Collect",_CHLHelpers.stopCollect)
        cleanup("Auto Break",_CHLHelpers.breakStop)
        env.ChliseHubGridStop=true
        for _,name in ipairs({"ChliseHubGridToken","ChliseHubCollectGeneration",
            "ChliseHubBreakGeneration","ChliseHubFarmGeneration","ChliseHubDropGeneration",
            "ChliseHubGuardGeneration","ChliseHubReturnRevision"}) do
            env[name]=(env[name] or 0)+1
        end
        env.ChliseHubNameSpoof=nil
        env.ChliseHubReturnMoving=false
        env.ChliseHubMovementOwner=nil
        guardPaused=false;dropPause=false
        for _,name in ipairs({"ChliseHubAfkConnection","ChliseHubWorldClosedConnection"}) do
            local connection=env[name]
            if connection then
                cleanup(name,function() connection:Disconnect() end)
                env[name]=nil
            end
        end
        for _,name in ipairs({"ChliseHubGridUI","ChliseHubBreakGridUI","ChliseHubCollectPriorityUI"}) do
            local popup=env[name]
            if popup then cleanup(name,function() popup:Destroy() end) end
        end
        if #failures>0 then error(table.concat(failures,"\n")) end
        if owner then owner.state="stopped";owner.window=nil end
    end)
end

_CHLHelpers.notifyStep("Auto Place / Break / Collect UI", true, "kontrol siap, fitur belum diuji")
_CHLHelpers.notifyStep("ChliseHub "..env.ChliseHubDisplayVersion.." startup", true)
do
    local guard = env.ChliseHubBootGuard
    if type(guard)=="table" and guard.version==env.ChliseHubDisplayVersion then
        guard.state="ready"
        guard.window=Window
        print("[CHLISEHUB]",env.ChliseHubDisplayVersion,"READY | single-instance | PHASE FARM + AUTO DROP")
    end
end
_CHLHelpers.hideStartupStatus()
print("World:", refs.world ~= nil)
print("Inventory:", refs.inv ~= nil)
print("Player:", refs.state ~= nil)
print("Place:", refs.place ~= nil)
print("ItemDB:", _CHLHelpers.validDB(db))
print("Animation Arm:", Anim.fn ~= nil)
print("Particle FX:", Anim.particles ~= nil)
print("Auto Place: 5x5 PLAYER-RELATIVE grid")
print("PNB: AUTO PLACE + AUTO COLLECT + AUTO BREAK (independent toggles)")
print("Auto Collect: PRIORITY 5x5 / SLIDER 1-6 (native request capped at 2)")
print("Auto Break: 5x5 PLAYER-RELATIVE / native punch + diagnostics / 140-1000ms")
print("PNB: Place/Break coordinated; Collect fully parallel")
print("Speed: 140-1000ms")
print("Floating Button: CH")
print("====================================")




