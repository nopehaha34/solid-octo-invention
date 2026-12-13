-- =====================================================================
--  CUTSCENE: "A FLOOD OF GARBAGE"   (client-side, AUTO-PLAYS when executed)
--  Claymore hero swarmed by Infected -> cuts many down -> about to fall
--  -> black smoke -> Human (purple Energy Sword) appears -> hugs him
--  -> both teleport away -> 3s later a mysterious smoke + a line.
-- =====================================================================
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")
local SoundService = game:GetService("SoundService")
local ContentProvider = game:GetService("ContentProvider")

local me = Players.LocalPlayer
local pg = me:WaitForChild("PlayerGui")
local cam = workspace.CurrentCamera
if pg:FindFirstChild("RescueMovie") then return end
local myChar = me.Character or me.CharacterAdded:Wait()
local myRoot = myChar:WaitForChild("HumanoidRootPart")

local C = Color3.fromRGB
local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)
local GOLD = C(255, 215, 120)
local PURPLE = C(150, 60, 255)
local RED = C(255, 70, 70)
local UP = Vector3.new(0, 1, 0)

-- ---------------------  SETTINGS (edit here)  ---------------------
-- Where the fight happens. nil = right where your character is standing when you run the script.
-- Example: CFrame.new(-598.2, 17.2, -1039.3, 1,0,0, 0,1,0, 0,0,1)
local MOVIE_CF = nil
local FOE_COUNT = 10                 -- how many Infected surround the hero (8 or more)
local TEAM_INFECTED = "infect"       -- team name must contain this (case-insensitive)
local TEAM_HUMAN = "human"
local GRIP_ADJUST = CFrame.new()     -- extra rotation/offset if a sword is held the wrong way
local SMOKE_LINE = "A flood of garbage"
local SND_HIT = nil                  -- optional "rbxassetid://..." played on every sword hit
local SND_SMOKE = nil                -- optional "rbxassetid://..." played on every smoke burst
-- -------------------------------------------------------------------

MOVIE_CF = MOVIE_CF or myRoot.CFrame
local startCF = myRoot.CFrame
local wasAnchored = myRoot.Anchored
local oldType = cam.CameraType
local stopped = false
local set = Instance.new("Folder")
set.Name = "RescueMovieSet"
set.Parent = workspace

-- =====================  GUI  =====================
local gui = Instance.new("ScreenGui")
gui.Name, gui.IgnoreGuiInset, gui.ResetOnSpawn, gui.DisplayOrder = "RescueMovie", true, false, 999
gui.Parent = pg
local function ui(class, sx, sy, x, y, z)
	local o = Instance.new(class)
	o.Size, o.Position, o.ZIndex = UDim2.fromScale(sx, sy), UDim2.fromScale(x, y), z or 2
	o.BackgroundColor3, o.BorderSizePixel = Color3.new(), 0
	if class ~= "Frame" then
		o.TextColor3, o.Font, o.TextScaled, o.Text = Color3.new(1, 1, 1), Enum.Font.GothamBold, true, ""
		o.BackgroundTransparency = 1
		o.TextStrokeTransparency = 0
	end
	o.Parent = gui
	return o
end
local barTop = ui("Frame", 1, .1, 0, 0, 1)
local barBot = ui("Frame", 1, .15, 0, .85, 1)
local sub = ui("TextLabel", .9, .11, .05, .865, 3)
local flashF = ui("Frame", 1, 1, 0, 0, 4)
flashF.BackgroundTransparency = 1
local fader = ui("Frame", 1, 1, 0, 0, 5) -- starts black
local title = ui("TextLabel", .85, .13, .075, .43, 6)
local skip = ui("TextButton", .14, .05, .84, .03, 7)
skip.Text = "Skip ✖"
skip.Activated:Connect(function() stopped = true end)

-- =====================  TIME / TWEEN  =====================
local function wait_(t)
	local e = os.clock() + t
	while os.clock() < e do
		if stopped then error("SKIP") end
		RunService.Heartbeat:Wait()
	end
end
local function tween(o, t, props, style, dir)
	local tw = TweenService:Create(o, TweenInfo.new(math.max(t, .01), style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props)
	tw:Play()
	return tw
end
local function spawnSafe(f) task.spawn(function() pcall(f) end) end
local function smooth(t) return t * t * (3 - 2 * t) end
local function flat(v) return Vector3.new(v.X, 0, v.Z) end

local function fade(dark, t)
	tween(fader, t or 1, {BackgroundTransparency = dark and 0 or 1})
	wait_((t or 1) + .1)
end
local function flash(a, t, color)
	flashF.BackgroundColor3 = color or WHITE
	flashF.BackgroundTransparency = 1 - a
	tween(flashF, t or .3, {BackgroundTransparency = 1})
end
local function part(size, pos, color, mat)
	local p = Instance.new("Part")
	p.Anchored, p.CanCollide, p.CastShadow = true, false, false
	p.Size, p.Position, p.Color = size, pos, color
	p.Material = mat or Enum.Material.Neon
	p.Parent = set
	return p
end

-- =====================  SOUNDS (optional)  =====================
local sounds = {}
local function mkSound(id, vol)
	if not id then return nil end
	local s = Instance.new("Sound")
	s.SoundId, s.Volume = id, vol or 2
	s.Parent = SoundService
	sounds[#sounds + 1] = s
	return s
end
local function playSnd(s, speed)
	if not s then return end
	s.PlaybackSpeed = speed or 1
	s.TimePosition = 0
	s:Play()
end
local sndHit = mkSound(SND_HIT)
local sndSmoke = mkSound(SND_SMOKE, 3)
if #sounds > 0 then
	task.spawn(function() pcall(function() ContentProvider:PreloadAsync(sounds) end) end)
end

-- =====================  CAMERA (own driver, so shake never fights tweens)  =====================
local camA, camB, camT0, camDur, camLook = nil, nil, 0, 1, nil
local shakeMag = 0
local function shot(from, at, to, t, atTo, lookPart)
	camA = CFrame.lookAt(from, at)
	camB = to and CFrame.lookAt(to, atTo or at) or camA
	camT0, camDur, camLook = os.clock(), t or 4, lookPart
end
local function shake(m) shakeMag = math.max(shakeMag, m) end

local conn = RunService.RenderStepped:Connect(function()
	if not camA then return end
	local k = smooth(math.clamp((os.clock() - camT0) / camDur, 0, 1))
	local cf = camA:Lerp(camB, k)
	if camLook and camLook.Parent then
		cf = CFrame.lookAt(cf.Position, camLook.Position)
	end
	if shakeMag > .01 then
		cf = cf * CFrame.new((math.random() - .5) * shakeMag, (math.random() - .5) * shakeMag, 0)
		shakeMag = shakeMag * .88
	end
	cam.CFrame = cf
end)

-- =====================  EFFECTS  =====================
local function boom(pos, color, size)
	for i = 1, 3 do
		local b = part(Vector3.one, pos, i == 1 and WHITE or color)
		b.Shape = Enum.PartType.Ball
		tween(b, .35 + i * .2, {Size = Vector3.one * size * i / 2, Transparency = 1})
		Debris:AddItem(b, 2)
	end
	for _ = 1, 14 do
		local d = part(Vector3.one * math.random(3, 9) / 10, pos, color)
		local dir = Vector3.new(math.random(-10, 10), math.random(-3, 10), math.random(-10, 10))
		tween(d, .8, {Position = pos + dir * size / 10, Orientation = dir * 30, Transparency = 1})
		Debris:AddItem(d, 1.5)
	end
end

local function sparks(pos, color, n, spd)
	for _ = 1, n do
		local d = part(Vector3.new(.25, .25, .25 + math.random() * .8), pos, color)
		local dir = (Vector3.new(math.random(-10, 10), math.random(-2, 10), math.random(-10, 10)) + Vector3.new(0, .1, 0)).Unit * (spd or 6) * (.4 + math.random())
		d.CFrame = CFrame.lookAt(pos, pos + dir)
		tween(d, .45, {Position = pos + dir, Transparency = 1})
		Debris:AddItem(d, .6)
	end
end

local function ring(pos, color, maxSize)
	local r = part(Vector3.new(.4, 2, 2), pos, color)
	r.Shape = Enum.PartType.Cylinder
	r.CFrame = CFrame.new(pos) * CFrame.Angles(0, 0, math.rad(90))
	tween(r, .7, {Size = Vector3.new(.2, maxSize, maxSize), Transparency = 1})
	Debris:AddItem(r, 1.2)
end

local function slashFX(pos, dirFlat, color, roll, len)
	len = len or 22
	local cf = CFrame.lookAt(pos, pos + dirFlat) * CFrame.Angles(0, 0, math.rad(roll or 35))
	local s = part(Vector3.new(1, .5, .5), pos, WHITE)
	s.CFrame = cf
	tween(s, .3, {Size = Vector3.new(len, .1, .1), Transparency = 1})
	local s2 = part(Vector3.new(1, .8, .8), pos, color or GOLD)
	s2.CFrame = cf
	tween(s2, .4, {Size = Vector3.new(len + 4, .3, .3), Transparency = 1})
	Debris:AddItem(s, 1)
	Debris:AddItem(s2, 1)
end

local function streak(a, b, color, w)
	local len = (b - a).Magnitude
	if len < .1 then return end
	local s = part(Vector3.new(w, w, len), (a + b) / 2, color)
	s.CFrame = CFrame.lookAt(a, b) * CFrame.new(0, 0, -len / 2)
	tween(s, .6, {Transparency = 1, Size = Vector3.new(.05, .05, len)})
	Debris:AddItem(s, .8)
end

local function bubble(pos, text, color, life)
	local anchor = part(Vector3.one * .2, pos, color)
	anchor.Transparency = 1
	local g = Instance.new("BillboardGui")
	g.Size, g.AlwaysOnTop = UDim2.fromOffset(260, 60), true
	g.Parent = anchor
	local l = Instance.new("TextLabel", g)
	l.Size, l.BackgroundTransparency = UDim2.fromScale(1, 1), 1
	l.TextColor3, l.TextStrokeTransparency = color, 0
	l.Font, l.TextScaled, l.Text = Enum.Font.GothamBold, true, text
	tween(anchor, life or 1.5, {Position = pos + Vector3.new(0, 6, 0)})
	Debris:AddItem(anchor, (life or 1.5) + .2)
end

-- billowing smoke made of soft balls
local function smokePuff(pos, radius, n, life, color)
	for _ = 1, n do
		local a = math.random() * math.pi * 2
		local r = math.random() * radius
		local p0 = pos + Vector3.new(math.cos(a) * r, math.random() * radius * .6, math.sin(a) * r)
		local s = part(Vector3.one * radius * (.3 + math.random() * .5), p0, color or C(12, 12, 16), Enum.Material.SmoothPlastic)
		s.Shape = Enum.PartType.Ball
		s.Transparency = .3
		local drift = Vector3.new((math.random() - .5) * radius, math.random() * radius * .8, (math.random() - .5) * radius)
		tween(s, life, {Position = p0 + drift, Size = s.Size * 2.2, Transparency = 1})
		Debris:AddItem(s, life + .2)
	end
end
local function blackSmoke(pos, radius)
	smokePuff(pos, radius, 40, 1.6, C(10, 10, 14))
	smokePuff(pos, radius * .7, 14, 1.3, C(50, 15, 90))
	ring(Vector3.new(pos.X, pos.Y - 1.2, pos.Z), C(30, 10, 60), radius * 5)
	playSnd(sndSmoke)
	shake(1.2)
end
local function smokeCloud(pos, radius, dur)
	spawnSafe(function()
		local e = os.clock() + dur
		while os.clock() < e and not stopped do
			smokePuff(pos, radius, 5, 2.4, math.random() < .5 and C(10, 10, 14) or C(60, 20, 110))
			task.wait(.05)
		end
	end)
end

-- =====================  ITEMS (workspace.Features.PickItem)  =====================
local function stand(name, size, color)
	warn("[Cutscene] " .. name .. " not found - using a stand-in part")
	local p = Instance.new("Part")
	p.Name, p.Anchored, p.CanCollide = name, true, false
	p.Size, p.Color, p.Material = size, color, Enum.Material.Metal
	p.CFrame = MOVIE_CF * CFrame.new(0, -2.5, -14)
	p.Parent = set
	return p
end
local claySrc, energySrc
do
	local f = workspace:WaitForChild("Features", 5)
	local pick = f and f:WaitForChild("PickItem", 5)
	claySrc = pick and pick:WaitForChild("Claymore", 5)
	energySrc = pick and pick:WaitForChild("Energy Sword", 5)
	if pick and not energySrc then
		for _, ch in ipairs(pick:GetChildren()) do
			if ch.Name:lower():find("energy", 1, true) then energySrc = ch break end
		end
	end
	claySrc = claySrc or stand("Claymore", Vector3.new(.7, 7, .3), C(190, 195, 205))
	energySrc = energySrc or stand("Energy Sword", Vector3.new(.4, 5, .2), PURPLE)
end
local function partsOf(inst)
	local t = {}
	if inst:IsA("BasePart") then t[1] = inst end
	for _, d in ipairs(inst:GetDescendants()) do
		if d:IsA("BasePart") then t[#t + 1] = d end
	end
	return t
end
local function cloneItem(src)
	local old = src.Archivable
	src.Archivable = true
	local c = src:Clone()
	src.Archivable = old
	for _, d in ipairs(c:GetDescendants()) do
		if d:IsA("BaseScript") or d:IsA("ClickDetector") or d:IsA("ProximityPrompt") then d:Destroy() end
	end
	return c
end

-- turn an item's energy purple (blade parts + every light / particle / trail on it)
local function purpleify(c)
	local ps = partsOf(c)
	local anyNeon = false
	for _, p in ipairs(ps) do
		if p.Material == Enum.Material.Neon or p.Material == Enum.Material.ForceField then anyNeon = true end
	end
	for _, p in ipairs(ps) do
		local glow = p.Material == Enum.Material.Neon or p.Material == Enum.Material.ForceField
		if glow or not anyNeon then
			for _, ch in ipairs(p:GetChildren()) do
				if ch:IsA("SurfaceAppearance") then ch:Destroy() end
			end
			if p:IsA("MeshPart") then p.TextureID = "" end
			p.Color = PURPLE
			if not anyNeon then p.Material = Enum.Material.Neon end
		end
	end
	for _, d in ipairs(c:GetDescendants()) do
		if d:IsA("PointLight") or d:IsA("SpotLight") or d:IsA("SurfaceLight") then
			d.Color = PURPLE
		elseif d:IsA("ParticleEmitter") then
			d.Color = ColorSequence.new(PURPLE)
		elseif d:IsA("Trail") or d:IsA("Beam") then
			d.Color = ColorSequence.new(PURPLE)
		elseif d:IsA("Fire") then
			d.Color, d.SecondaryColor = PURPLE, PURPLE
		elseif d:IsA("Sparkles") then
			d.SparkleColor = PURPLE
		elseif d:IsA("Highlight") then
			d.FillColor, d.OutlineColor = PURPLE, PURPLE
		elseif d:IsA("Decal") or d:IsA("Texture") then
			d.Color3 = PURPLE
		end
	end
	local anchorPart = ps[1]
	if anchorPart then
		local l = Instance.new("PointLight")
		l.Color, l.Range, l.Brightness = PURPLE, 14, 3
		l.Parent = anchorPart
		local sp = Instance.new("Sparkles")
		sp.SparkleColor = PURPLE
		sp.Parent = anchorPart
	end
end

-- =====================  ACTORS  =====================
local function actor(src, tag, tagColor, tint)
	local old = src.Archivable
	src.Archivable = true
	local m = src:Clone()
	src.Archivable = old
	if not m then error("clone failed") end
	for _, d in ipairs(m:GetDescendants()) do
		if d:IsA("BaseScript") or d:IsA("Tool") or d:IsA("ForceField") or d:IsA("BillboardGui") then
			d:Destroy()
		elseif tint and (d:IsA("Shirt") or d:IsA("Pants") or d:IsA("ShirtGraphic") or d:IsA("BodyColors") or d:IsA("SurfaceAppearance")) then
			d:Destroy()
		end
	end
	for _, d in ipairs(m:GetDescendants()) do
		if d:IsA("BasePart") then
			d.Anchored, d.CanCollide, d.LocalTransparencyModifier = false, false, 0
			if tint and d.Name ~= "HumanoidRootPart" then
				d.Color = tint
				if d:IsA("MeshPart") then d.TextureID = "" end
			end
		end
	end
	local hum = m:FindFirstChildOfClass("Humanoid")
	local root = m:FindFirstChild("HumanoidRootPart")
	if not root then error("no root") end
	root.Anchored, m.PrimaryPart = true, root
	if hum then hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None end
	m.Parent = set

	local a = {m = m, root = root, name = tag, joints = {}, orig = {}, held = nil}
	for _, d in ipairs(m:GetDescendants()) do
		local obj, prop
		if d:IsA("Motor6D") then
			obj, prop = d, "C0"
		elseif d:IsA("AnimationConstraint") and d.Attachment0 then
			obj, prop = d.Attachment0, "CFrame"
		end
		if obj then
			a.joints[(d.Name:gsub(" ", ""))] = {obj = obj, prop = prop, base = obj[prop]}
		end
		if d:IsA("BasePart") or d:IsA("Decal") then a.orig[d] = d.Transparency end
	end

	local function rot(j, x, z)
		return CFrame.new(j.base.Position) * CFrame.Angles(math.rad(x), 0, math.rad(z or 0)) * j.base.Rotation
	end
	function a:set(name, x, z)
		local j = self.joints[name]
		if j then j.obj[j.prop] = rot(j, x, z) end
	end
	function a:joint(name, x, z, t)
		local j = self.joints[name]
		if j then tween(j.obj, t or .25, {[j.prop] = rot(j, x, z)}) end
	end
	function a:pose(rs, ls, rh, lh, t)
		self:joint("RightShoulder", rs, 0, t)
		self:joint("LeftShoulder", ls, 0, t)
		self:joint("RightHip", rh, 0, t)
		self:joint("LeftHip", lh, 0, t)
	end
	function a:idle(t)
		self:pose(self.held and 40 or 0, 0, 0, 0, t or .25)
		self:joint("Waist", 0, 0, t or .25)
		self:joint("Neck", 0, 0, t or .25)
		self:joint("RightKnee", 0, 0, t or .25)
		self:joint("LeftKnee", 0, 0, t or .25)
	end
	function a:guard(t) -- combat stance
		self:joint("Waist", -20, 0, t or .1)
		self:pose(125, 70, 35, -35, t or .1)
	end
	function a:setVisible(v)
		for d, o in pairs(self.orig) do
			if d.Parent and d.Name ~= "HumanoidRootPart" then d.Transparency = v and o or 1 end
		end
		if self.tag then self.tag.Enabled = v end
	end
	function a:fadeOut(t)
		for d, _ in pairs(self.orig) do
			if d.Parent and d.Name ~= "HumanoidRootPart" then tween(d, t, {Transparency = 1}) end
		end
	end
	function a:turn(pos) -- instantly face a world position
		local p = self.root.Position
		self.root.CFrame = CFrame.lookAt(p, Vector3.new(pos.X, p.Y, pos.Z))
	end

	-- walk / run to a world position (per-frame animation)
	function a:go(x, y, z, t, mode)
		local from, to = self.root.Position, Vector3.new(x, y, z)
		local dir = flat(to - from)
		if dir.Magnitude < .05 then return end
		dir = dir.Unit
		local freq = mode == "run" and 18 or 9
		local amp = mode == "run" and 55 or 35
		local start = os.clock()
		while os.clock() - start < t do
			if stopped then error("SKIP") end
			local el = os.clock() - start
			local pos = from:Lerp(to, el / t)
			local sw = math.sin(el * freq) * amp
			pos = pos + Vector3.new(0, math.abs(math.sin(el * freq)) * .12, 0)
			local cf = CFrame.lookAt(pos, pos + dir) * (mode == "run" and CFrame.Angles(math.rad(-10), 0, 0) or CFrame.new())
			if not (self.held and mode == "run") then
				self:set("RightShoulder", -sw)
			else
				self:set("RightShoulder", 150)
			end
			self:set("LeftShoulder", sw)
			self:set("RightHip", sw); self:set("LeftHip", -sw)
			self:set("RightKnee", -math.max(-sw, 0)); self:set("LeftKnee", -math.max(sw, 0))
			self.root.CFrame = cf
			RunService.RenderStepped:Wait()
		end
		self.root.CFrame = CFrame.lookAt(to, to + dir)
		self:idle(.2)
	end

	-- hold a sword in the right hand (clone of a PickItem); purple = recolour the energy
	function a:equipItem(src, purple)
		local hand = self.m:FindFirstChild("RightHand") or self.m:FindFirstChild("Right Arm")
		if not hand then return end
		local c = cloneItem(src)
		if purple then purpleify(c) end
		c.Parent = set
		local ps = partsOf(c)
		local main = c:FindFirstChild("Handle")
		if not (main and main:IsA("BasePart")) then
			main = (c:IsA("Model") and c.PrimaryPart) or ps[1]
		end
		if not main then return end
		local rel = {}
		for _, p in ipairs(ps) do rel[p] = main.CFrame:ToObjectSpace(p.CFrame) end
		local att = hand:FindFirstChild("RightGripAttachment")
		local handGrip = att and att.CFrame or (CFrame.new(0, -1, 0) * CFrame.Angles(math.rad(-90), 0, 0))
		local toolGrip = c:IsA("Tool") and c.Grip:Inverse() or CFrame.new()
		local base = hand.CFrame * handGrip * toolGrip * GRIP_ADJUST
		for _, p in ipairs(ps) do
			p.Anchored, p.CanCollide, p.Massless = false, false, true
			p.CFrame = base * rel[p]
			if p ~= main then
				local w = Instance.new("WeldConstraint")
				w.Part0, w.Part1 = main, p
				w.Parent = p
			end
		end
		local w = Instance.new("WeldConstraint")
		w.Part0, w.Part1 = hand, main
		w.Parent = main
		self.held = c
	end

	-- slash with the held weapon (right arm: overhead -> down)
	function a:slash()
		self:joint("RightShoulder", 175, 0, .18)
		self:joint("Waist", -15, 0, .18)
		wait_(.2)
		self:joint("RightShoulder", 25, 0, .1)
		self:joint("Waist", 20, 0, .1)
		wait_(.12)
	end

	-- name tag
	if tag then
		local head = m:FindFirstChild("Head")
		if head then
			local g = Instance.new("BillboardGui")
			g.Size, g.StudsOffset, g.AlwaysOnTop = UDim2.fromOffset(200, 28), Vector3.new(0, 3, 0), true
			g.Parent = head
			local l = Instance.new("TextLabel", g)
			l.Size, l.BackgroundTransparency = UDim2.fromScale(1, 1), 1
			l.TextColor3, l.TextStrokeTransparency = tagColor or WHITE, 0
			l.Font, l.TextSize, l.Text = Enum.Font.GothamBold, 16, tag
			a.tag = g
		end
	end
	return a
end

-- usable characters of other players, split by team
local function playersByTeam(keyword)
	local match, others = {}, {}
	for _, p in ipairs(Players:GetPlayers()) do
		if p ~= me then
			local ch = p.Character
			local hum = ch and ch:FindFirstChildOfClass("Humanoid")
			if ch and hum and hum.Health > 0 and ch:FindFirstChild("HumanoidRootPart") and ch:FindFirstChild("Head") then
				local tn = p.Team and p.Team.Name:lower() or ""
				if tn:find(keyword, 1, true) then match[#match + 1] = p else others[#others + 1] = p end
			end
		end
	end
	return match, others
end

-- the swarm: Infected players' looks, repeated; stand-ins if there are none
local function makeFoes(count)
	local infected, others = playersByTeam(TEAM_INFECTED)
	local pool = #infected > 0 and infected or others
	local list = {}
	for i = 1, count do
		local a
		local p = pool[(i - 1) % math.max(#pool, 1) + 1]
		if p then
			local ok, res = pcall(actor, p.Character, nil, RED)
			if ok then a = res end
		end
		if not a then a = actor(myChar, nil, RED, C(70, 110, 60)) end
		list[i] = a
	end
	return list
end

-- the rescuer: a player from the Human team
local function makeHuman()
	local humans, others = playersByTeam(TEAM_HUMAN)
	local pool = #humans > 0 and humans or others
	local p = pool[math.random(math.max(#pool, 1))]
	if p then
		local ok, res = pcall(actor, p.Character, p.DisplayName, C(90, 200, 255))
		if ok then return res end
	end
	return actor(myChar, "Human", C(90, 200, 255), C(215, 225, 240))
end

-- =====================  THE MOVIE  =====================
local function hideReal(on)
	for _, d in ipairs(myChar:GetDescendants()) do
		if d:IsA("BasePart") then d.LocalTransparencyModifier = on and 1 or 0 end
	end
end
local keepHidden = true
local hideConn = RunService.RenderStepped:Connect(function()
	if keepHidden and myChar.Parent then hideReal(true) end
end)

local function movie()
	myRoot.Anchored = true
	local hero = actor(myChar, me.DisplayName, C(255, 220, 90))
	hero.root.CFrame = MOVIE_CF
	hero:equipItem(claySrc)
	hero:guard(.05)
	local H = MOVIE_CF.Position
	local gy = H.Y

	FOE_COUNT = math.max(FOE_COUNT, 8)
	local foes = makeFoes(FOE_COUNT)
	local human = makeHuman()
	human.root.CFrame = MOVIE_CF + Vector3.new(0, -50, 0)
	human:setVisible(false)

	local alive = {}
	for i, f in ipairs(foes) do
		local ang = (i - 1) / FOE_COUNT * math.pi * 2 + (math.random() - .5) * .3
		local p = H + Vector3.new(math.cos(ang), 0, math.sin(ang)) * 15
		f.root.CFrame = CFrame.lookAt(p, H)
		alive[i] = f
	end

	local function say(text, t)
		sub.Text = text
		wait_(t)
		sub.Text = ""
	end
	local function orbit(ang, dist, h, t, sweep)
		local function at(a) return H + Vector3.new(math.cos(a), 0, math.sin(a)) * dist + UP * h end
		shot(at(ang), H + UP * 2, at(ang + (sweep or .5)), t, H + UP * 2)
	end
	local function ringDir(f)
		local d = flat(f.root.Position - H)
		return d.Magnitude > .1 and d.Unit or Vector3.new(1, 0, 0)
	end

	-- move several actors at once; items = {{a=, to=, face=}, ...}
	local function groupGo(items, t, mode)
		local starts = {}
		for i, it in ipairs(items) do starts[i] = it.a.root.Position end
		local freq = mode == "run" and 18 or 9
		local amp = mode == "run" and 55 or 35
		local start = os.clock()
		while os.clock() - start < t do
			if stopped then error("SKIP") end
			local el = os.clock() - start
			for i, it in ipairs(items) do
				local a, from = it.a, starts[i]
				local dir = flat(it.to - from)
				if dir.Magnitude > .05 then
					dir = dir.Unit
					local ph = el * freq + i
					local sw = math.sin(ph) * amp
					local pos = from:Lerp(it.to, el / t) + Vector3.new(0, math.abs(math.sin(ph)) * .12, 0)
					a:set("RightShoulder", -sw); a:set("LeftShoulder", sw)
					a:set("RightHip", sw); a:set("LeftHip", -sw)
					a.root.CFrame = CFrame.lookAt(pos, pos + dir) * (mode == "run" and CFrame.Angles(math.rad(-10), 0, 0) or CFrame.new())
				end
			end
			RunService.RenderStepped:Wait()
		end
		for _, it in ipairs(items) do
			local to = Vector3.new(it.to.X, gy, it.to.Z)
			it.a.root.CFrame = CFrame.lookAt(to, Vector3.new(it.face.X, gy, it.face.Z))
			it.a:idle(.2)
		end
	end

	-- flung through the air, tumbling, landing on the back facing faceDir
	local function knock(a, toPos, faceDir, t)
		local from = a.root.Position
		local land = Vector3.new(toPos.X, gy - 1.8, toPos.Z)
		a:pose(150, 150, 20, -20, .1)
		local start = os.clock()
		while os.clock() - start < t do
			if stopped then error("SKIP") end
			local k = (os.clock() - start) / t
			local pos = from:Lerp(land, k) + UP * (math.sin(k * math.pi) * 5)
			a.root.CFrame = CFrame.lookAt(pos, pos + faceDir) * CFrame.Angles(math.rad(90 + 360 * k), 0, 0)
			RunService.RenderStepped:Wait()
		end
		a.root.CFrame = CFrame.lookAt(land, land + faceDir) * CFrame.Angles(math.rad(90), 0, 0)
		a:pose(60, 30, 25, 5, .2)
	end

	local function defeat(f)
		for i, x in ipairs(alive) do
			if x == f then table.remove(alive, i) break end
		end
		local out = ringDir(f)
		local from = f.root.Position
		spawnSafe(function() knock(f, from + out * (7 + math.random() * 4), -out, .45) end)
	end

	local function hitFX(f, roll)
		local p = f.root.Position
		slashFX(p + UP * 1.5, ringDir(f), GOLD, roll or math.random(-40, 40), 20)
		sparks(p + UP * 1.5, WHITE, 12, 8)
		boom(p + UP * 1.5, GOLD, 8)
		shake(1.2)
		playSnd(sndHit, .9 + math.random() * .3)
	end

	-- one Infected lunges in, the hero cuts him down
	local function kill(f, noLunge)
		if not noLunge then
			local to = H + ringDir(f) * 3.6
			f:go(to.X, gy, to.Z, .2, "run")
			f:turn(H)
		end
		hero:turn(f.root.Position)
		spawnSafe(function()
			wait_(.2)
			hitFX(f)
			defeat(f)
		end)
		hero:slash()
	end

	local function takeAlive(n)
		local pool, out = {}, {}
		for _, f in ipairs(alive) do pool[#pool + 1] = f end
		for _ = 1, math.min(n, #pool) do
			out[#out + 1] = table.remove(pool, math.random(#pool))
		end
		return out
	end

	-- ---------- SCENE 1: surrounded ----------
	orbit(0, 20, 12, 3.2, .9)
	fade(false)
	local items = {}
	for _, f in ipairs(foes) do
		items[#items + 1] = {a = f, to = H + ringDir(f) * 6, face = H}
	end
	groupGo(items, 2.4, "walk")
	hero:guard(.1)
	orbit(2, 11, 3, 2.4, .6)
	wait_(.6)

	-- ---------- SCENE 2: round 1 - single kills ----------
	for i = 1, 3 do
		orbit(math.random() * 6.28, 12, 3.5, 1.8, .4)
		kill(takeAlive(1)[1])
		hero:guard(.1)
		wait_(.15)
	end

	-- ---------- SCENE 3: round 2 - spin slash through three ----------
	orbit(math.random() * 6.28, 10, 5, 2.4, .7)
	local targets = takeAlive(3)
	local sitems = {}
	for _, f in ipairs(targets) do
		sitems[#sitems + 1] = {a = f, to = H + ringDir(f) * 3.4, face = H}
	end
	groupGo(sitems, .25, "run")
	hero:pose(100, 70, 25, -25, .05)
	do
		local base = H
		local ry = hero.root.CFrame.Rotation
		local t, start, hit = .45, os.clock(), false
		while os.clock() - start < t do
			if stopped then error("SKIP") end
			local k = (os.clock() - start) / t
			hero.root.CFrame = CFrame.new(base) * CFrame.Angles(0, k * math.pi * 2, 0) * ry
			if not hit and k > .4 then
				hit = true
				for _, f in ipairs(targets) do hitFX(f, 0); defeat(f) end
				ring(H - UP * 2.7, GOLD, 30)
				shake(2.2)
			end
			RunService.RenderStepped:Wait()
		end
		hero.root.CFrame = CFrame.new(base) * ry
	end
	hero:guard(.1)
	wait_(.5)

	-- ---------- SCENE 4: round 3 - he gets hit ----------
	orbit(math.random() * 6.28, 9, 3, 2.6, .5)
	local pair = takeAlive(2)
	local pitems = {}
	for _, f in ipairs(pair) do
		pitems[#pitems + 1] = {a = f, to = H + ringDir(f) * 3.2, face = H}
	end
	groupGo(pitems, .22, "run")
	for _, f in ipairs(pair) do f:joint("RightShoulder", 100, 0, .08) end
	wait_(.1)
	bubble(H + UP * 5, "!!", RED, 1)
	boom(H + UP * 1.5, WHITE, 10)
	flash(.4, .3, RED)
	shake(2.4)
	hero:joint("Waist", 30, 0, .08)
	wait_(.35)
	-- he cuts one of them; the other backs off
	local other = pair[2]
	spawnSafe(function()
		local to = H + ringDir(other) * 6
		other:go(to.X, gy, to.Z, .4, "walk")
		other:turn(H)
	end)
	kill(pair[1], true)
	hero:guard(.1)
	while #alive > 3 do
		kill(takeAlive(1)[1])
		hero:guard(.1)
	end
	wait_(.3)

	-- ---------- SCENE 5: exhausted, on one knee, 3 left ----------
	local ritems = {}
	for _, f in ipairs(alive) do
		ritems[#ritems + 1] = {a = f, to = H + ringDir(f) * 3.8, face = H}
	end
	orbit(1, 9, 1.5, 4, 1.2)
	groupGo(ritems, .9, "walk")
	tween(hero.root, .5, {CFrame = hero.root.CFrame - UP * 1.4})
	hero:joint("RightHip", 85, 0, .4)
	hero:joint("RightKnee", -90, 0, .4)
	hero:joint("Waist", -30, 0, .4)
	hero:joint("RightShoulder", 20, 0, .4)
	for _, f in ipairs(alive) do f:pose(170, 170, 10, -10, .4) end
	say(me.DisplayName .. ": ...Not... yet...", 2.4)

	-- ---------- SCENE 6: black smoke - the Human appears ----------
	-- stand in the biggest gap between the 3 remaining Infected
	local angs = {}
	for _, f in ipairs(alive) do
		local v = f.root.Position - H
		angs[#angs + 1] = math.atan2(v.Z, v.X)
	end
	local best, bestScore = 0, -1
	for deg = 0, 350, 10 do
		local a = math.rad(deg)
		local sc = math.huge
		for _, b in ipairs(angs) do
			sc = math.min(sc, math.abs((a - b + math.pi) % (math.pi * 2) - math.pi))
		end
		if sc > bestScore then best, bestScore = a, sc end
	end
	local gap = Vector3.new(math.cos(best), 0, math.sin(best))
	local humanPos = Vector3.new(H.X, gy, H.Z) + gap * 3.8

	local camS = humanPos + Vector3.new(-gap.Z, 0, gap.X) * 9 + UP * 3 + gap * 4
	shot(camS, humanPos + UP * 2, camS - gap * 3, 3.6, humanPos + UP * 2)
	flash(.6, .5, BLACK)
	blackSmoke(humanPos + UP * 1.5, 6)
	for _, f in ipairs(alive) do bubble(f.root.Position + UP * 5, "?!", WHITE, 1.2) end
	wait_(.5)
	blackSmoke(humanPos + UP * 1.5, 5)
	human.root.CFrame = CFrame.lookAt(humanPos, Vector3.new(H.X, gy, H.Z))
	human:setVisible(true)
	human:equipItem(energySrc, true)
	human:idle(.1)
	boom(humanPos + UP * 1.5, PURPLE, 14)
	ring(humanPos - UP * 2.7, PURPLE, 22)
	shake(1.4)
	wait_(1.2)

	-- ---------- SCENE 7: the Human hugs him ----------
	local hugPos = Vector3.new(H.X, gy, H.Z) + gap * 1.5
	local camHug = (hugPos + H) / 2 + Vector3.new(-gap.Z, 0, gap.X) * 8 + UP * 2
	shot(camHug, (hugPos + H) / 2 + UP * 1.5, camHug - Vector3.new(-gap.Z, 0, gap.X) * 2, 3, (hugPos + H) / 2 + UP * 1.5)
	human:go(hugPos.X, gy, hugPos.Z, .3, "run")
	human:turn(H)
	hero:turn(hugPos)
	human:pose(95, 95, 0, 0, .15)
	human:joint("Waist", -20, 0, .15)
	hero:joint("LeftShoulder", 80, 0, .2)
	hero:joint("RightShoulder", 60, 0, .2)
	wait_(1.1)

	-- ---------- SCENE 8: both teleport away ----------
	local mp = (hero.root.Position + human.root.Position) / 2
	flash(.8, .5, WHITE)
	blackSmoke(mp + UP * 1.5, 5)
	streak(mp, mp + UP * 90, PURPLE, 3)
	streak(mp, mp + UP * 90, WHITE, 1)
	ring(mp - UP * 2.7, PURPLE, 26)
	if hero.held then hero.held:Destroy(); hero.held = nil end
	if human.held then human.held:Destroy(); human.held = nil end
	hero:setVisible(false)
	human:setVisible(false)
	shake(1.8)

	-- 3 seconds later: the Infected look around...
	local campos = H + Vector3.new(0, 6, 0) + gap * -14
	shot(campos, H + UP * 2, campos + UP * 2, 3, H + UP * 2)
	spawnSafe(function()
		wait_(.6)
		for _, f in ipairs(alive) do bubble(f.root.Position + UP * 5, "?", WHITE, 1.4) end
		wait_(1.2)
		for _, f in ipairs(alive) do bubble(f.root.Position + UP * 5, "...", WHITE, 1.2) end
	end)
	wait_(3)

	-- ---------- SCENE 9: a mysterious smoke + the line ----------
	local camM = H + Vector3.new(-gap.Z, 0, gap.X) * 15 + UP * 1
	shot(camM, H + UP * 6, camM + UP * 1.5, 6, H + UP * 7)
	smokeCloud(H, 8, 6)
	flash(.5, .6, C(20, 0, 40))
	shake(.8)
	for _, f in ipairs(alive) do
		f:pose(160, 160, 10, -10, .3)
		bubble(f.root.Position + UP * 5, "!", RED, 1.2)
	end
	wait_(1.2)
	title.Text = SMOKE_LINE
	title.TextTransparency, title.TextStrokeTransparency = 1, 1
	tween(title, 1, {TextTransparency = 0, TextStrokeTransparency = 0})
	wait_(4)
	tween(title, .8, {TextTransparency = 1, TextStrokeTransparency = 1})
	wait_(.8)
	fade(true, 1)
end

-- =====================  RUN  =====================
cam.CameraType = Enum.CameraType.Scriptable
local ok, err = pcall(movie)
if not ok and not tostring(err):find("SKIP") then warn(err) end

-- =====================  RESTORE THE NORMAL SCREEN  =====================
stopped = true
keepHidden = false
hideConn:Disconnect()
conn:Disconnect()
shakeMag, camA = 0, nil
for _, s in ipairs(sounds) do s:Destroy() end
set:Destroy()
hideReal(false)
if myRoot.Parent then
	myRoot.CFrame = startCF
	myRoot.AssemblyLinearVelocity = Vector3.zero
	myRoot.Anchored = wasAnchored
end
cam.CameraType = oldType
local h = myChar:FindFirstChildOfClass("Humanoid")
if h then cam.CameraSubject = h end
barTop:Destroy(); barBot:Destroy(); sub:Destroy(); skip:Destroy(); flashF:Destroy(); title:Destroy()
tween(fader, 1, {BackgroundTransparency = 1})
task.wait(1.2)
gui:Destroy()
