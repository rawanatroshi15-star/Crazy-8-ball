--[[=========================================================
  🎱 Crazy 8 Ball — Aim Line + Bounce Prediction  (V2.2)
  - Overlay محلي فقط (لا يُرسل شيئاً للسيرفر)

  V2.2 (مقارنة بـ V2.1) — سلاسة + خطوط أطول:
   1) تأخير الخط: كان الاتجاه يؤخذ من زاوية الشبكة (AimBroadcast)
      المتأخرة والمتقطعة. الآن الاتجاه من العصا المحلية (بدون تأخير)
      وزاوية الشبكة تُستخدم فقط لمعايرة انحراف ثابت (عندما تثبت العصا).
   2) البطء والتقطيع:
        - كان يُمسح workspace.Tables + ClientVisuals كل 0.6 ثانية
          (آلاف المجسمات) ويُحسب محور كل عصا مرشّحة كل فريم.
          الآن: مسح في الخلفية كل 5 ثوانٍ + حدث DescendantAdded،
          ومحور عصا واحدة فقط يُحسب كل فريم.
        - كل خصائص الواجهة تُكتب فقط عند تغيّرها (Diff-cache) بدل كل فريم.
        - حساب المسار بدون تخصيص Vector2 داخل الحلقات + الجيوب تُبنى مرة.
        - قص الخطوط على حدود الشاشة (خطوط ضخمة خارج الشاشة كانت تختفي).
   3) خطوط أطول:
        - ارتدادات البيضاء حتى 10 (افتراضي 5).
        - الكرة المصدومة: حتى 8 ارتدادات وطول يتحكم به "طول الخطوط".
        - مسار البيضاء بعد الاصطدام: حتى 6 ارتدادات (كان ارتداد واحد).
        - خفوت الخط مع كل ارتداد أخف (الأجزاء البعيدة تبقى ظاهرة).
   4) جديد: سمك الخط ، الإطار الأسود (إيقافه = أسرع) ، طول الخطوط.
=========================================================]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local RS = game:GetService("ReplicatedStorage")

local LP = Players.LocalPlayer
local Camera = workspace.CurrentCamera

local env = (typeof(getgenv) == "function" and getgenv()) or _G
if env.C8Line_Kill then
	pcall(env.C8Line_Kill)
	env.C8Line_Kill = nil
end

local BIND = "C8AimLine_V22"
local Running = true
local conns = {}
local function track(c) conns[#conns + 1] = c return c end
local atan2 = math.atan2 or function(y, x) return math.atan(y, x) end
local floor, sqrt = math.floor, math.sqrt

--=========================================================
-- CONFIG
--=========================================================
local CFG = {
	Enabled = true,
	Bounces = 5,         -- ارتدادات البيضاء (1..10)
	ObjBounces = 3,      -- ارتدادات الكرة المصدومة (0..8)
	AfterBounces = 2,    -- ارتدادات البيضاء بعد الاصطدام (0..6)
	LenMul = 2.0,        -- مضاعف طول مسار الكرة المصدومة/البيضاء بعد الاصطدام
	Fade = 0.07,         -- خفوت الشفافية لكل ارتداد
	Source = 1,          -- 1 = AUTO (عصا + معايرة الشبكة) ، 2 = العصا فقط ، 3 = الكاميرا
	Ghost = true,
	ObjPath = true,
	Pockets = true,      -- كشف دخول الجيب
	ShowPockets = false, -- إظهار فم الجيب وأطراف الحافة (للمعايرة)
	PocketScale = 1.0,   -- حجم فم الجيب (1.0 = قياس رسمي)
	MiniMap = true,
	MapPos = 1,          -- 1 أعلى يمين ، 2 أعلى يسار ، 3 أسفل يمين ، 4 أسفل يسار
	MapSize = 2,         -- 1..4
	MapRot = 0,          -- تدوير الخريطة بمضاعفات 90°
	MapCustom = nil,     -- {x, y} بعد سحب الخريطة
	HUD = true,
	Outline = true,      -- إطار أسود حول الخطوط (إيقافه أسرع)
	Cushion = 0.29,
	BallR = 0.18,
	Thick = 3,
}
local SOURCES = { "AUTO (عصا+معايرة)", "العصا فقط", "الكاميرا" }
local MAP_W = { 110, 150, 200, 260 }

-- أبعاد الطاولة الرسمية (WPA) بمقياس اللعبة: 1 بوصة = 0.16 ستد
local CORNER_MOUTH = 0.736   -- فم الجيب الزاوي ≈ 4.6 بوصة (بين طرفي الحافتين)
local SIDE_MOUTH = 0.816     -- فم الجيب الجانبي ≈ 5.1 بوصة
local NOSE_R = 0.04          -- استدارة طرف الحافة ≈ 0.25 بوصة
local EDGE_MARGIN = 0.04     -- أقل مسافة أمان للحكم "مؤكد"
local NET_AGREE = math.rad(6)        -- أقصى فرق بين الشبكة والعصا
local STEADY_TOL = math.rad(0.3)     -- ثبات العصا المطلوب لمعايرة الشبكة

local STICK_MAX_DIST, CAMERA_MAX_DIST = 45, 70
local STICK_PERP_MAX = 1.2 -- أقصى بعد عمودي بين محور العصا ومركز البيضاء

--=========================================================
-- أدوات واجهة
--=========================================================
local function corner(o, r)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r)
	c.Parent = o
end

local gui = Instance.new("ScreenGui")
gui.Name = "C8AimLine"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 999990
do
	local okp = false
	if typeof(gethui) == "function" then
		okp = pcall(function() gui.Parent = gethui() end)
	end
	if not okp then okp = pcall(function() gui.Parent = game:GetService("CoreGui") end) end
	if not okp then gui.Parent = LP:WaitForChild("PlayerGui") end
end

local layer = Instance.new("Frame")
layer.Size = UDim2.new(1, 0, 1, 0)
layer.BackgroundTransparency = 1
layer.BorderSizePixel = 0
layer.Active = false
layer.ZIndex = 1
layer.Parent = gui

-- كل الكتابات على الواجهة عبر حالة مخزنة: لا نكتب خاصية إلا إذا تغيّرت
local pool = { lines = {}, circles = {}, strokes = {}, lst = {}, cst = {} }
local drawn = { l = 0, c = 0 }

local function getLine(i)
	local f = pool.lines[i]
	if not f then
		f = Instance.new("Frame")
		f.BorderSizePixel = 0
		f.AnchorPoint = Vector2.new(0.5, 0.5)
		f.ZIndex = 2
		f.Visible = false
		f.Parent = layer
		pool.lines[i] = f
		pool.lst[i] = { vis = false }
	end
	return f, pool.lst[i]
end

local function getCircle(i)
	local f = pool.circles[i]
	if not f then
		f = Instance.new("Frame")
		f.BackgroundTransparency = 1
		f.BorderSizePixel = 0
		f.AnchorPoint = Vector2.new(0.5, 0.5)
		f.ZIndex = 3
		f.Visible = false
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(1, 0)
		c.Parent = f
		local s = Instance.new("UIStroke")
		s.Thickness = 2
		s.Parent = f
		f.Parent = layer
		pool.circles[i] = f
		pool.strokes[i] = s
		pool.cst[i] = { vis = false }
	end
	return f, pool.strokes[i], pool.cst[i]
end

local NEAR = 0.2

local function seg2d(ax, ay, bx, by, color, thick, transp)
	local dx, dy = bx - ax, by - ay
	local len = sqrt(dx * dx + dy * dy)
	if len < 1 then return end
	drawn.l = drawn.l + 1
	local f, st = getLine(drawn.l)
	local mx = floor((ax + bx) + 0.5) / 2          -- دقة نصف بكسل
	local my = floor((ay + by) + 0.5) / 2
	local L = floor(len + 0.5)
	local rot = floor(math.deg(atan2(dy, dx)) * 20 + 0.5) / 20
	transp = transp or 0
	if st.col ~= color then st.col = color f.BackgroundColor3 = color end
	if st.tr ~= transp then st.tr = transp f.BackgroundTransparency = transp end
	if st.mx ~= mx or st.my ~= my then
		st.mx, st.my = mx, my
		f.Position = UDim2.fromOffset(mx, my)
	end
	if st.L ~= L or st.th ~= thick then
		st.L, st.th = L, thick
		f.Size = UDim2.fromOffset(L, thick)
	end
	if st.rot ~= rot then st.rot = rot f.Rotation = rot end
	if not st.vis then st.vis = true f.Visible = true end
end

local function circle2d(px, py, rad, color, th, trans)
	if rad < 2 then rad = 2 end
	drawn.c = drawn.c + 1
	local f, s, st = getCircle(drawn.c)
	local x, y = floor(px * 2 + 0.5) / 2, floor(py * 2 + 0.5) / 2
	local r = floor(rad * 2 + 0.5) / 2
	th = th or 2
	trans = trans or 0
	if st.x ~= x or st.y ~= y then
		st.x, st.y = x, y
		f.Position = UDim2.fromOffset(x, y)
	end
	if st.r ~= r then
		st.r = r
		f.Size = UDim2.fromOffset(r * 2, r * 2)
	end
	if st.col ~= color then st.col = color s.Color = color end
	if st.th ~= th then st.th = th s.Thickness = th end
	if st.tr ~= trans then st.tr = trans s.Transparency = trans end
	if not st.vis then st.vis = true f.Visible = true end
end

--[[CLIP_BEGIN]]
-- قص قطعة على مستطيل (Liang–Barsky) بدون أي جداول مؤقتة
local function clipLine(ax, ay, bx, by, x0, y0, x1, y1)
	local dx, dy = bx - ax, by - ay
	local t0, t1 = 0, 1
	-- left
	local p, q = -dx, ax - x0
	if p == 0 then
		if q < 0 then return nil end
	else
		local r = q / p
		if p < 0 then
			if r > t1 then return nil end
			if r > t0 then t0 = r end
		else
			if r < t0 then return nil end
			if r < t1 then t1 = r end
		end
	end
	-- right
	p, q = dx, x1 - ax
	if p == 0 then
		if q < 0 then return nil end
	else
		local r = q / p
		if p < 0 then
			if r > t1 then return nil end
			if r > t0 then t0 = r end
		else
			if r < t0 then return nil end
			if r < t1 then t1 = r end
		end
	end
	-- top
	p, q = -dy, ay - y0
	if p == 0 then
		if q < 0 then return nil end
	else
		local r = q / p
		if p < 0 then
			if r > t1 then return nil end
			if r > t0 then t0 = r end
		else
			if r < t0 then return nil end
			if r < t1 then t1 = r end
		end
	end
	-- bottom
	p, q = dy, y1 - ay
	if p == 0 then
		if q < 0 then return nil end
	else
		local r = q / p
		if p < 0 then
			if r > t1 then return nil end
			if r > t0 then t0 = r end
		else
			if r < t0 then return nil end
			if r < t1 then t1 = r end
		end
	end
	return ax + t0 * dx, ay + t0 * dy, ax + t1 * dx, ay + t1 * dy
end
--[[CLIP_END]]

-- أوامر الخطوط (تُرسم على مرحلتين: إطار أسود ثم الخط الملون)
local cmd = { n = 0 }
local CLIP_M = 60
local function pushLine(a, b, color, thick, transp, casing)
	local cf = Camera.CFrame
	local za = -(cf:PointToObjectSpace(a)).Z
	local zb = -(cf:PointToObjectSpace(b)).Z
	if za < NEAR and zb < NEAR then return end
	if za < NEAR then
		a = a:Lerp(b, (NEAR - za) / (zb - za))
	elseif zb < NEAR then
		b = b:Lerp(a, (NEAR - zb) / (za - zb))
	end
	local pa = Camera:WorldToViewportPoint(a)
	local pb = Camera:WorldToViewportPoint(b)
	local vp = Camera.ViewportSize
	local ax, ay, bx, by = clipLine(pa.X, pa.Y, pb.X, pb.Y, -CLIP_M, -CLIP_M, vp.X + CLIP_M, vp.Y + CLIP_M)
	if not ax then return end
	local n = cmd.n + 1
	cmd.n = n
	local c = cmd[n]
	if not c then
		c = {}
		cmd[n] = c
	end
	c[1], c[2], c[3], c[4] = ax, ay, bx, by
	c[5], c[6], c[7] = color, thick, transp
	c[8] = CFG.Outline and casing or nil
end

local function flushLines()
	for i = 1, cmd.n do
		local c = cmd[i]
		if c[8] then seg2d(c[1], c[2], c[3], c[4], c[8], c[6] + 3, 0.45) end
	end
	for i = 1, cmd.n do
		local c = cmd[i]
		seg2d(c[1], c[2], c[3], c[4], c[5], c[6], c[7])
	end
	cmd.n = 0
end

local function drawCircle(c, r, color, th, trans)
	local cf = Camera.CFrame
	if -(cf:PointToObjectSpace(c)).Z < NEAR then return end
	local p = Camera:WorldToViewportPoint(c)
	local q = Camera:WorldToViewportPoint(c + cf.RightVector * r)
	local rad = sqrt((q.X - p.X) ^ 2 + (q.Y - p.Y) ^ 2)
	if rad > 4000 then return end
	circle2d(p.X, p.Y, rad, color, th, trans)
end

local function endFrame()
	for i = drawn.l + 1, #pool.lines do
		local st = pool.lst[i]
		if st.vis then
			st.vis = false
			pool.lines[i].Visible = false
		end
	end
	for i = drawn.c + 1, #pool.circles do
		local st = pool.cst[i]
		if st.vis then
			st.vis = false
			pool.circles[i].Visible = false
		end
	end
end

-- اختبار عرض الواجهة
local testUntil = 0
local function drawTest()
	if os.clock() >= testUntil then return end
	local vp = Camera.ViewportSize
	local cx, cy = vp.X / 2, vp.Y / 2
	local red, grn = Color3.fromRGB(255, 60, 60), Color3.fromRGB(60, 255, 120)
	seg2d(cx - 90, cy - 90, cx + 90, cy + 90, red, 4, 0)
	seg2d(cx - 90, cy + 90, cx + 90, cy - 90, red, 4, 0)
	seg2d(cx - 110, cy - 110, cx + 110, cy - 110, grn, 3, 0)
	seg2d(cx + 110, cy - 110, cx + 110, cy + 110, grn, 3, 0)
	seg2d(cx + 110, cy + 110, cx - 110, cy + 110, grn, 3, 0)
	seg2d(cx - 110, cy + 110, cx - 110, cy - 110, grn, 3, 0)
	circle2d(cx, cy, 60, Color3.new(1, 1, 1), 2, 0)
end

-- علامة نصية فوق الفتحة المستهدفة
local tag = Instance.new("TextLabel")
tag.AnchorPoint = Vector2.new(0.5, 1)
tag.Size = UDim2.fromOffset(150, 22)
tag.BackgroundColor3 = Color3.fromRGB(10, 10, 14)
tag.BackgroundTransparency = 0.25
tag.BorderSizePixel = 0
tag.Font = Enum.Font.GothamBold
tag.TextSize = 14
tag.TextColor3 = Color3.new(1, 1, 1)
tag.Text = ""
tag.Visible = false
tag.ZIndex = 6
tag.Parent = gui
corner(tag, 6)
local tagWorld, tagText, tagCol
local tagState = { text = "", col = nil, vis = false, x = 0, y = 0 }

-- لوحة النص العلوية (HUD)
local hud = Instance.new("TextLabel")
hud.AnchorPoint = Vector2.new(0.5, 0)
hud.Position = UDim2.new(0.5, 0, 0, 44)
hud.Size = UDim2.fromOffset(330, 28)
hud.BackgroundColor3 = Color3.fromRGB(35, 35, 42)
hud.BackgroundTransparency = 0.12
hud.BorderSizePixel = 0
hud.Font = Enum.Font.GothamBold
hud.TextScaled = true
hud.TextColor3 = Color3.new(1, 1, 1)
hud.Text = ""
hud.Visible = false
hud.ZIndex = 15
hud.Parent = gui
corner(hud, 8)
do
	local tc = Instance.new("UITextSizeConstraint")
	tc.MaxTextSize = 16
	tc.MinTextSize = 9
	tc.Parent = hud
	local pd = Instance.new("UIPadding")
	pd.PaddingLeft, pd.PaddingRight = UDim.new(0, 8), UDim.new(0, 8)
	pd.Parent = hud
end
local hudState = { text = "", bg = nil, vis = false }

-- الخريطة العلوية (تُسحب بالإصبع)
local mm = Instance.new("Frame")
mm.Name = "Map"
mm.BackgroundColor3 = Color3.fromRGB(14, 78, 52)
mm.BackgroundTransparency = 0.1
mm.BorderSizePixel = 0
mm.ClipsDescendants = true
mm.Active = true
mm.ZIndex = 10
mm.Visible = false
mm.Parent = gui
corner(mm, 8)
do
	local s = Instance.new("UIStroke")
	s.Color = Color3.fromRGB(235, 235, 235)
	s.Thickness = 2
	s.Parent = mm
end
local mmState = { W = 0, H = 0, pos = nil }
do
	local dragIn, startPos, startAbs
	mm.InputBegan:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			dragIn, startPos, startAbs = i, i.Position, mm.AbsolutePosition
		end
	end)
	track(UIS.InputChanged:Connect(function(i)
		if not dragIn then return end
		local same = (i == dragIn)
			or (dragIn.UserInputType == Enum.UserInputType.MouseButton1
				and i.UserInputType == Enum.UserInputType.MouseMovement)
		if not same then return end
		local d = i.Position - startPos
		local vp = gui.AbsoluteSize
		local sz = mm.AbsoluteSize
		local x = math.clamp(startAbs.X + d.X, 0, math.max(0, vp.X - sz.X))
		local y = math.clamp(startAbs.Y + d.Y, 0, math.max(0, vp.Y - sz.Y))
		CFG.MapCustom = { x, y }
	end))
	track(UIS.InputEnded:Connect(function(i)
		if dragIn and (i == dragIn or (dragIn.UserInputType == Enum.UserInputType.MouseButton1
			and i.UserInputType == Enum.UserInputType.MouseButton1)) then
			dragIn = nil
		end
	end))
end
local mmPool = { l = {}, d = {}, s = {}, lst = {}, dst = {} }
local mmN = { l = 0, d = 0 }

local function mmLine(ax, ay, bx, by, col, th, tr)
	local dx, dy = bx - ax, by - ay
	local len = sqrt(dx * dx + dy * dy)
	if len < 0.5 then return end
	mmN.l = mmN.l + 1
	local i = mmN.l
	local f = mmPool.l[i]
	if not f then
		f = Instance.new("Frame")
		f.BorderSizePixel = 0
		f.AnchorPoint = Vector2.new(0.5, 0.5)
		f.ZIndex = 12
		f.Visible = false
		f.Parent = mm
		mmPool.l[i] = f
		mmPool.lst[i] = { vis = false }
	end
	local st = mmPool.lst[i]
	tr = tr or 0
	local mx, my = floor((ax + bx) + 0.5) / 2, floor((ay + by) + 0.5) / 2
	local L = floor(len * 2 + 0.5) / 2
	local rot = floor(math.deg(atan2(dy, dx)) * 20 + 0.5) / 20
	if st.col ~= col then st.col = col f.BackgroundColor3 = col end
	if st.tr ~= tr then st.tr = tr f.BackgroundTransparency = tr end
	if st.mx ~= mx or st.my ~= my then
		st.mx, st.my = mx, my
		f.Position = UDim2.fromOffset(mx, my)
	end
	if st.L ~= L or st.th ~= th then
		st.L, st.th = L, th
		f.Size = UDim2.fromOffset(L, th)
	end
	if st.rot ~= rot then st.rot = rot f.Rotation = rot end
	if not st.vis then st.vis = true f.Visible = true end
end

local function mmDot(x, y, rad, fill, sc, sth, ft)
	mmN.d = mmN.d + 1
	local i = mmN.d
	local f = mmPool.d[i]
	if not f then
		f = Instance.new("Frame")
		f.BorderSizePixel = 0
		f.AnchorPoint = Vector2.new(0.5, 0.5)
		f.ZIndex = 13
		f.Visible = false
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(1, 0)
		c.Parent = f
		local s = Instance.new("UIStroke")
		s.Parent = f
		f.Parent = mm
		mmPool.d[i] = f
		mmPool.s[i] = s
		mmPool.dst[i] = { vis = false }
	end
	local s, st = mmPool.s[i], mmPool.dst[i]
	local px, py = floor(x * 2 + 0.5) / 2, floor(y * 2 + 0.5) / 2
	local r = floor(rad * 2 + 0.5) / 2
	local fc = fill or Color3.new(0, 0, 0)
	local ftr = fill and (ft or 0) or 1
	if st.x ~= px or st.y ~= py then
		st.x, st.y = px, py
		f.Position = UDim2.fromOffset(px, py)
	end
	if st.r ~= r then
		st.r = r
		f.Size = UDim2.fromOffset(r * 2, r * 2)
	end
	if st.fc ~= fc then st.fc = fc f.BackgroundColor3 = fc end
	if st.ft ~= ftr then st.ft = ftr f.BackgroundTransparency = ftr end
	local sen = sc ~= nil
	if st.sen ~= sen then st.sen = sen s.Enabled = sen end
	if sen then
		if st.sc ~= sc then st.sc = sc s.Color = sc end
		local t = sth or 1
		if st.sth ~= t then st.sth = t s.Thickness = t end
	end
	if not st.vis then st.vis = true f.Visible = true end
end

local function mmFinish()
	for i = mmN.l + 1, #mmPool.l do
		local st = mmPool.lst[i]
		if st.vis then
			st.vis = false
			mmPool.l[i].Visible = false
		end
	end
	for i = mmN.d + 1, #mmPool.d do
		local st = mmPool.dst[i]
		if st.vis then
			st.vis = false
			mmPool.d[i].Visible = false
		end
	end
end

--=========================================================
-- أدوات عامة + تنسيق نصوص للتقرير
--=========================================================
local function sum(v, depth)
	depth = depth or 0
	local t = typeof(v)
	if t == "table" then
		if depth >= 2 then return "{...}" end
		local out, n = {}, 0
		for k, x in pairs(v) do
			n = n + 1
			if n > 12 then out[#out + 1] = "..." break end
			out[#out + 1] = tostring(k) .. "=" .. sum(x, depth + 1)
		end
		return "{" .. table.concat(out, ", ") .. "}"
	elseif t == "Vector3" then
		return string.format("V3(%.3f,%.3f,%.3f)", v.X, v.Y, v.Z)
	elseif t == "Vector2" then
		return string.format("V2(%.3f,%.3f)", v.X, v.Y)
	elseif t == "CFrame" then
		local p, l = v.Position, v.LookVector
		return string.format("CF(pos %.2f,%.2f,%.2f look %.2f,%.2f,%.2f)", p.X, p.Y, p.Z, l.X, l.Y, l.Z)
	elseif t == "Instance" then
		return v:GetFullName()
	elseif t == "number" then
		return string.format("%.4f", v)
	end
	return tostring(v)
end

local function fmt2(v) return string.format("(%.2f, %.2f)", v.X, v.Y) end

--=========================================================
-- ألوان الكرات
--=========================================================
local PAL = {
	Color3.fromRGB(250, 214, 0), Color3.fromRGB(20, 90, 220), Color3.fromRGB(235, 40, 40),
	Color3.fromRGB(130, 60, 190), Color3.fromRGB(255, 125, 10), Color3.fromRGB(10, 160, 70),
	Color3.fromRGB(150, 30, 40), Color3.fromRGB(25, 25, 25),
}
local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)
local infoCache = setmetatable({}, { __mode = "k" })

local function chromaOf(c)
	return math.max(c.R, c.G, c.B) - math.min(c.R, c.G, c.B)
end

-- يرجع { col, num, stripe, cue }
local function ballInfo(part)
	local ci = infoCache[part]
	if ci then return ci end
	local nm = part.Name
	local info = { col = WHITE, num = nil, stripe = false, cue = false }
	if nm:lower():find("cue", 1, true) then
		info.cue = true
	else
		local num = tonumber(nm:match("(%d+)"))
		if not num then
			local a = part:GetAttribute("Number") or part:GetAttribute("BallNumber") or part:GetAttribute("Id")
			num = tonumber(a)
		end
		if num and num >= 1 and num <= 15 then
			info.num = num
			info.stripe = num >= 9
		end
		local col
		local at = part:GetAttribute("Color")
		if typeof(at) == "Color3" then
			col = at
		elseif typeof(at) == "BrickColor" then
			col = at.Color
		end
		if not col and chromaOf(part.Color) > 0.22 then col = part.Color end
		if not col and info.num then col = PAL[(info.num - 1) % 8 + 1] end
		if not col then
			for _, d in ipairs(part:GetDescendants()) do
				local c2
				if d:IsA("SpecialMesh") then
					local vc = d.VertexColor
					c2 = Color3.new(vc.X, vc.Y, vc.Z)
				elseif d:IsA("SurfaceAppearance") then
					c2 = d.Color
				end
				if c2 and chromaOf(c2) > 0.22 then
					col = c2
					break
				end
			end
		end
		if not col then
			local pc = part.Color
			if math.max(pc.R, pc.G, pc.B) < 0.2 then
				col = pc
			else
				local h = 0
				for i = 1, #nm do h = (h * 31 + nm:byte(i)) % 997 end
				col = Color3.fromHSV((h % 360) / 360, 0.75, 1)
			end
		end
		info.col = col
	end
	infoCache[part] = info
	return info
end

local function ballLabel(part, bi)
	return bi.num and ("#" .. bi.num) or part.Name
end

-- لون الخط + لون الإطار (للقراءة على أي قماش)
local function lineCol(col)
	local l = 0.299 * col.R + 0.587 * col.G + 0.114 * col.B
	if l < 0.22 then return col:Lerp(WHITE, 0.3), WHITE end
	return col, BLACK
end

--=========================================================
-- الهندسة: إطار الطاولة + العصا
--=========================================================
local function frameOf(cloth)
	local cf = cloth.CFrame
	local ux = Vector3.new(cf.XVector.X, 0, cf.XVector.Z)
	local uz = Vector3.new(cf.ZVector.X, 0, cf.ZVector.Z)
	if ux.Magnitude < 1e-3 or uz.Magnitude < 1e-3 then return nil end
	return cloth.Position, ux.Unit, uz.Unit
end

local function charPos()
	local ch = LP.Character
	local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
	return hrp and hrp.Position or nil
end

-- أجزاء العصا: تُجمع مرة كل ثانيتين (لا GetDescendants كل فريم)
local stickParts = setmetatable({}, { __mode = "k" })
local function partsOf(inst)
	local c = stickParts[inst]
	local now = os.clock()
	if c and now - c.t < 2 then return c.list end
	local list = {}
	if inst:IsA("BasePart") then
		list[1] = inst
	else
		for _, p in ipairs(inst:GetDescendants()) do
			if p:IsA("BasePart") then
				list[#list + 1] = p
				if #list >= 40 then break end
			end
		end
	end
	stickParts[inst] = { t = now, list = list }
	return list
end

-- المحور الأطول للعصا بتحليل PCA على زوايا الأجزاء المرئية
-- يرجع: اتجاه أفقي (غير مقلوب) ، المركز ، نسبة الاستطالة
local BX, BY, BZ = {}, {}, {}
local function stickAxis(inst)
	local list = partsOf(inst)
	local n = 0
	local cx, cy, cz = 0, 0, 0
	for _, p in ipairs(list) do
		if p.Parent and p.Transparency < 0.95 then
			local cf, s = p.CFrame, p.Size * 0.5
			for sx = -1, 1, 2 do
				for sy = -1, 1, 2 do
					for sz = -1, 1, 2 do
						local w = cf * Vector3.new(sx * s.X, sy * s.Y, sz * s.Z)
						n = n + 1
						BX[n], BY[n], BZ[n] = w.X, w.Y, w.Z
						cx, cy, cz = cx + w.X, cy + w.Y, cz + w.Z
					end
				end
			end
		end
	end
	if n == 0 then return nil end
	cx, cy, cz = cx / n, cy / n, cz / n
	local xx, xy, xz, yy, yz, zz = 0, 0, 0, 0, 0, 0
	for i = 1, n do
		local a, b, c = BX[i] - cx, BY[i] - cy, BZ[i] - cz
		xx, xy, xz = xx + a * a, xy + a * b, xz + a * c
		yy, yz, zz = yy + b * b, yz + b * c, zz + c * c
	end
	local vx, vy, vz = 0.8, 0.45, 0.3
	local l1 = 0
	for _ = 1, 12 do
		local wx = xx * vx + xy * vy + xz * vz
		local wy = xy * vx + yy * vy + yz * vz
		local wz = xz * vx + yz * vy + zz * vz
		local m = sqrt(wx * wx + wy * wy + wz * wz)
		if m < 1e-9 then return nil end
		vx, vy, vz = wx / m, wy / m, wz / m
		l1 = m
	end
	local rest = (xx + yy + zz) - l1
	if rest < 1e-9 then rest = 1e-9 end
	local ratio = l1 / rest
	if ratio < 2 then return nil end -- ليس جسماً طويلاً
	local h = Vector3.new(vx, 0, vz)
	if h.Magnitude < 0.08 then return nil end
	return h.Unit, Vector3.new(cx, cy, cz), ratio
end

local function isStickName(n)
	n = n:lower()
	if n:find("ball", 1, true) or n:find("stub", 1, true) then return false end
	return (n:find("cue", 1, true) or n:find("stick", 1, true)
		or n:find("taco", 1, true) or n:find("queue", 1, true)) ~= nil
end

-- مسح العصي في الخلفية (على دفعات) — لا يوقف الفريمات
local stickCands, stickScanT, scanBusy, stickDirty = {}, -10, false, true
local function scanSticksAsync()
	if scanBusy then return end
	scanBusy = true
	stickDirty = false
	stickScanT = os.clock()
	task.spawn(function()
		pcall(function()
			local found, count = {}, 0
			local function consider(root, limit)
				if not root then return end
				local okd, list = pcall(root.GetDescendants, root)
				if not okd then return end
				for i = 1, math.min(#list, limit) do
					local d = list[i]
					if (d:IsA("Model") or d:IsA("BasePart")) and isStickName(d.Name) then
						found[#found + 1] = d
					end
					count = count + 1
					if count % 250 == 0 then
						task.wait()
						if not Running then return end
					end
				end
			end
			consider(workspace:FindFirstChild("ClientVisuals"), 2500)
			consider(workspace:FindFirstChild("Tables"), 4000)
			consider(LP.Character, 600)
			consider(Camera, 400)
			for _, d in ipairs(workspace:GetChildren()) do
				if (d:IsA("Model") or d:IsA("BasePart")) and isStickName(d.Name) then
					found[#found + 1] = d
				end
			end
			local set = {}
			for _, d in ipairs(found) do set[d] = true end
			local out = {}
			for _, d in ipairs(found) do
				local nested = false
				local a = d.Parent
				while a and a ~= workspace and a ~= game do
					if set[a] then
						nested = true
						break
					end
					a = a.Parent
				end
				if not nested then out[#out + 1] = d end
			end
			stickCands = out
		end)
		scanBusy = false
	end)
end

local cvHooked = nil
local function hookCV(cvf)
	if cvHooked == cvf then return end
	cvHooked = cvf
	track(cvf.DescendantAdded:Connect(function(d)
		if isStickName(d.Name) then stickDirty = true end
	end))
end

local cueCache = { t = -10, list = {}, balls = nil }
local function getCues(balls)
	local now = os.clock()
	if cueCache.balls == balls and now - cueCache.t < 0.5 then
		local ok = true
		for _, c in ipairs(cueCache.list) do
			if not c[1].Parent then ok = false break end
		end
		if ok then return cueCache.list end
	end
	local list = {}
	for _, f in ipairs(balls:GetChildren()) do
		local c = f:FindFirstChild("CueBall")
		if c and c:IsA("BasePart") then list[#list + 1] = { c, f } end
	end
	cueCache.t, cueCache.list, cueCache.balls = now, list, balls
	return list
end

local kidsCache = setmetatable({}, { __mode = "k" })
local function kidsOf(folder)
	local c = kidsCache[folder]
	local now = os.clock()
	if c and now - c.t < 0.5 then return c.list end
	local list = {}
	for _, b in ipairs(folder:GetChildren()) do
		if b:IsA("BasePart") then list[#list + 1] = b end
	end
	kidsCache[folder] = { t = now, list = list }
	return list
end

local tableCache = setmetatable({}, { __mode = "k" })
local function tableOf(folder, num)
	local c = tableCache[folder]
	if c and c.cloth.Parent then return c.tbl, c.cloth end
	local tbls = workspace:FindFirstChild("Tables")
	local tbl = tbls and num and tbls:FindFirstChild("Table_" .. num)
	local cloth = tbl and tbl:FindFirstChild("Cloth")
	if cloth and cloth:IsA("BasePart") then
		tableCache[folder] = { tbl = tbl, cloth = cloth }
		return tbl, cloth
	end
	return nil, nil
end

local lastStick = { dir = nil, t = -10, bc = nil }
local sel = { inst = nil, bc = nil, t = -10 }

local function nearestCue(cues, refPos)
	local best, bestD
	for _, c in ipairs(cues) do
		local d = (c[1].Position - refPos).Magnitude
		if not bestD or d < bestD then best, bestD = c, d end
	end
	return best, bestD
end

-- هل محور العصا مصطف مع هذه البيضاء؟ يرجع الاتجاه (من العصا نحو البيضاء) والبعد العمودي
local function stickAlign(inst, cue)
	local h, cen = stickAxis(inst)
	if not h then return nil end
	local cp = cue.Position
	local v = Vector3.new(cp.X - cen.X, 0, cp.Z - cen.Z)
	local along = v:Dot(h)
	local perp = (v - h * along).Magnitude
	if perp <= STICK_PERP_MAX and math.abs(along) <= STICK_MAX_DIST then
		return (along < 0) and -h or h, perp
	end
	return nil
end

-- اختيار كامل (محدود المعدل): أي عصا مصطفة مع أي بيضاء
local function selectStick(cvf, cues)
	local best, bestCue, bestDir, bestScore
	local seen = {}
	local function consider(inst)
		if seen[inst] or not inst.Parent then return end
		seen[inst] = true
		local rough
		if inst:IsA("BasePart") then
			rough = inst.Position
		else
			local okp, pv = pcall(inst.GetPivot, inst)
			if okp then rough = pv.Position end
		end
		if not rough then return end
		local _, dr = nearestCue(cues, rough)
		if not dr or dr > STICK_MAX_DIST + 30 then return end
		for _, c in ipairs(cues) do
			local dir, perp = stickAlign(inst, c[1])
			if dir then
				local score = perp
				if inst.Name:lower() == "cuestick" then score = score - 0.5 end
				if not bestScore or score < bestScore then
					bestScore, best, bestCue, bestDir = score, inst, c, dir
				end
			end
		end
	end
	local fast = cvf and cvf:FindFirstChild("CueStick")
	if fast then consider(fast) end
	for _, inst in ipairs(stickCands) do consider(inst) end
	return best, bestCue, bestDir
end

local function pickContext()
	local cvf = workspace:FindFirstChild("ClientVisuals")
	local balls = cvf and cvf:FindFirstChild("Balls")
	if not balls then return nil, "لا يوجد ClientVisuals.Balls (ادخل مباراة)" end
	hookCV(cvf)

	local cues = getCues(balls)
	if #cues == 0 then return nil, "لا توجد كرة بيضاء" end

	local now = os.clock()
	local stick, sdir, bestCue
	if CFG.Source <= 2 then
		if stickDirty or now - stickScanT > 5 then scanSticksAsync() end

		-- 1) العصا المختارة سابقاً: فحص رخيص كل فريم
		if sel.inst and sel.inst.Parent and sel.bc and sel.bc[1].Parent then
			local d = stickAlign(sel.inst, sel.bc[1])
			if d then stick, sdir, bestCue = sel.inst, d, sel.bc end
		end
		-- 2) اختيار كامل بمعدل محدود
		if not sdir and now - sel.t >= 0.25 then
			sel.t = now
			local inst, bc, d = selectStick(cvf, cues)
			sel.inst, sel.bc = inst, bc
			if inst then stick, sdir, bestCue = inst, d, bc end
		end

		local haveCands = (#stickCands > 0) or (cvf:FindFirstChild("CueStick") ~= nil)
		if sdir then
			lastStick.bc = bestCue
		elseif haveCands then
			-- توجد عصي لكن لا واحدة مصطفة مع البيضاء (ليس دورك / العصا مخفية)
			local lb = lastStick.bc
			if lb and lb[1].Parent and lastStick.dir and now - lastStick.t < 0.6 then
				bestCue = lb
			else
				return nil, "العصا غير مصطفة مع البيضاء (ليس دورك؟)"
			end
		end
	end

	local usedStick = sdir ~= nil
	if not bestCue then
		local ref = charPos() or Camera.CFrame.Position
		local c, d = nearestCue(cues, ref)
		if c and d > CAMERA_MAX_DIST then
			local c2, d2 = nearestCue(cues, Camera.CFrame.Position)
			if c2 and d2 < d then c, d = c2, d2 end
		end
		if not c then return nil, "لا توجد كرة بيضاء" end
		if d > CAMERA_MAX_DIST then return nil, "الطاولة بعيدة (" .. math.floor(d) .. ")" end
		bestCue = c
	end

	local cue, folder = bestCue[1], bestCue[2]
	local num = folder.Name:match("Balls_(.+)")
	local tbl, cloth = tableOf(folder, num)
	if not cloth then
		return nil, "لا توجد Table_" .. tostring(num) .. "/Cloth"
	end
	return {
		folder = folder, cue = cue, num = num, tbl = tbl, cloth = cloth,
		stick = stick, sdir = sdir, fallback = (CFG.Source <= 2 and not usedStick),
		kids = kidsOf(folder),
	}
end

--=========================================================
-- زاوية التصويب من اللعبة (AimBroadcast) — للمعايرة فقط
-- الحمولة: { tableId, userId, angle(rad), ... }
-- اتجاه الطاولة المحلي = ( -cos(angle) , +sin(angle) )
-- الزاوية متأخرة ومتقطعة (شبكة) لذلك لا تُستخدم للرسم المباشر،
-- بل لحساب انحراف ثابت بين العصا والزاوية عندما تكون العصا ثابتة.
--=========================================================
local netAim = {}   -- [tableId] = { ang, uid, t, seq }
local netTrust = {} -- [tableId] = true بعد التأكد من موافقة العصا
local calib = {}    -- [tableId] = { bias, has, hist, seq }

do
	local NET = RS:FindFirstChild("Net")
	local rm = NET and NET:FindFirstChild("AimBroadcast")
	if rm and (rm:IsA("RemoteEvent") or rm:IsA("UnreliableRemoteEvent")) then
		track(rm.OnClientEvent:Connect(function(...)
			local a = table.pack(...)
			local t = (type(a[1]) == "table") and a[1] or a
			local tid, uid, ang = tonumber(t[1]), tonumber(t[2]), tonumber(t[3])
			if tid and ang then
				local prev = netAim[tid]
				netAim[tid] = { ang = ang, uid = uid, t = os.clock(), seq = (prev and prev.seq or 0) + 1 }
			end
		end))
	end
end

local function netDirection(ctx)
	local tid = tonumber(ctx.num)
	local na = tid and netAim[tid]
	if not na or os.clock() - na.t > 0.6 then return nil end
	local _, ux, uz = frameOf(ctx.cloth)
	if not ux then return nil end
	local v = ux * (-math.cos(na.ang)) + uz * math.sin(na.ang)
	if v.Magnitude < 1e-3 then return nil end
	return v.Unit, tid
end

--[[CALIB_BEGIN]]
local PI = math.pi
local function wrapPi(a)
	return (a + PI) % (2 * PI) - PI
end

local function pushHist(hist, now, ang)
	hist[#hist + 1] = { now, ang }
	while #hist > 0 and now - hist[1][1] > 0.9 do table.remove(hist, 1) end
end

-- هل بقيت زاوية العصا ثابتة (ضمن tol) منذ الزمن t0 حتى الآن؟
local function steadyWindow(hist, t0, tol)
	local n = #hist
	if n == 0 then return false end
	local latest = hist[n][2]
	local seen = false
	for i = n, 1, -1 do
		local h = hist[i]
		if h[1] < t0 then break end
		seen = true
		if math.abs(wrapPi(h[2] - latest)) > tol then return false end
	end
	return seen
end

-- عينة معايرة واحدة: angS = زاوية العصا الآن ، angN = زاوية الشبكة ، tNet = وقت وصولها
local function calibSample(cal, now, angS, angN, tNet, agree, tol)
	local diff = wrapPi(angN - angS)
	if math.abs(diff) > agree then return false end
	if not steadyWindow(cal.hist, tNet - 0.12, tol) then return false end
	if cal.has then
		cal.bias = cal.bias + wrapPi(diff - cal.bias) * 0.45
	else
		cal.bias, cal.has = diff, true
	end
	return true
end
--[[CALIB_END]]

local function getCal(tid)
	local c = calib[tid]
	if not c then
		c = { bias = 0, has = false, hist = {}, seq = 0 }
		calib[tid] = c
	end
	return c
end

local function localAngle(v, ux, uz)
	return atan2(v:Dot(uz), v:Dot(ux))
end

local function aimDirection(ctx)
	local now = os.clock()
	if CFG.Source <= 2 then
		local _, ux, uz = frameOf(ctx.cloth)
		local tid = tonumber(ctx.num)
		if ctx.sdir and ux then
			-- الاتجاه من العصا المحلية (بدون أي تأخير)
			local angS = localAngle(ctx.sdir, ux, uz)
			local cal = tid and getCal(tid)
			if cal then
				pushHist(cal.hist, now, angS)
				if CFG.Source == 1 then
					local na = netAim[tid]
					if na and na.seq ~= cal.seq and now - na.t < 0.3 then
						cal.seq = na.seq
						local nd = netDirection(ctx)
						if nd then
							local angN = localAngle(nd, ux, uz)
							if calibSample(cal, now, angS, angN, na.t, NET_AGREE, STEADY_TOL) then
								netTrust[tid] = true
							end
						end
					end
					if cal.has then
						local a = angS + cal.bias
						local v = ux * math.cos(a) + uz * math.sin(a)
						lastStick.dir, lastStick.t = v, now
						return v, "stick+cal"
					end
				end
			end
			lastStick.dir, lastStick.t = ctx.sdir, now
			return ctx.sdir, "stick"
		end
		-- العصا غير متاحة: زاوية الشبكة الموثوقة ثم آخر اتجاه معروف
		if CFG.Source == 1 then
			local nd, tid2 = netDirection(ctx)
			if nd and tid2 and netTrust[tid2] then
				lastStick.dir, lastStick.t = nd, now
				return nd, "net*"
			end
		end
		if lastStick.dir and now - lastStick.t < 0.6 then
			return lastStick.dir, "stick*"
		end
	end
	local cf = Camera.CFrame
	local l = Vector3.new(cf.LookVector.X, 0, cf.LookVector.Z)
	if l.Magnitude < 0.25 then
		local u = Vector3.new(cf.UpVector.X, 0, cf.UpVector.Z)
		if u.Magnitude < 0.05 then return nil end
		return u.Unit, "camera-top"
	end
	return l.Unit, "camera"
end

--=========================================================
-- الجيوب بنموذج الحافتين (Jaws) + المحاكاة
--  لكل جيب نقطتا طرف حافة (a, b) ؛ فم الجيب هو القطعة بينهما.
--  الكرة تدخل فقط إذا عبر مركزها القطعة a-b وبقي على بعد ≥ (نصف قطر
--  الكرة + استدارة الطرف) من كل طرف ؛ وإلا تضرب الحافة.
--=========================================================
--[[PHYS_BEGIN]]
local function buildPockets(FX, FZ, tc, hs, longX)
	local list = {}
	local function add(ax, az, bx, bz, side, R)
		local a, b = Vector2.new(ax, az), Vector2.new(bx, bz)
		list[#list + 1] = {
			a = a, b = b, c = (a + b) / 2, R = R or (b - a).Magnitude / 2, side = side,
			ax = ax, ay = az, bx = bx, by = bz, ex = bx - ax, ey = bz - az,
		}
	end
	for _, sx in ipairs({ -1, 1 }) do
		for _, sz in ipairs({ -1, 1 }) do
			add(sx * (FX - tc), sz * FZ, sx * FX, sz * (FZ - tc), false)
		end
	end
	for _, sg in ipairs({ -1, 1 }) do
		if longX then
			add(-hs, sg * FZ, hs, sg * FZ, true, hs)
		else
			add(sg * FX, -hs, sg * FX, hs, true, hs)
		end
	end
	return list
end

local EV_WX = { k = "wall", axis = "x" }
local EV_WZ = { k = "wall", axis = "z" }

-- P = { Hx, Hz, FX, FZ, r, RN, tc, hs, longX, pockets, margin }
-- يرجع دالة trace(p, d, obstacles, maxBounces, maxLen) بدون تخصيص Vector2 داخل الحلقات
local function makeTrace(P)
	local Hx, Hz, FX, FZ = P.Hx, P.Hz, P.FX, P.FZ
	local r2sq = (2 * P.r) * (2 * P.r)
	local RN = P.RN
	local RNsq = RN * RN
	local pockets = P.pockets
	local np = #pockets
	local usePk = np > 0
	local longX, tc, hs = P.longX, P.tc, P.hs
	local margin = P.margin
	local huge, sqrt, abs = math.huge, math.sqrt, math.abs

	local function xWallOk(z)
		if not usePk then return true end
		local az = abs(z)
		if az > FZ - tc then return false end
		if (not longX) and az < hs then return false end
		return true
	end
	local function zWallOk(x)
		if not usePk then return true end
		local ax = abs(x)
		if ax > FX - tc then return false end
		if longX and ax < hs then return false end
		return true
	end

	return function(p, d, obstacles, maxBounces, maxLen)
		local segs, hit = {}, nil
		local remaining = maxLen
		local px, py, dx, dy = p.X, p.Y, d.X, d.Y
		local nObs = #obstacles
		for i = 0, maxBounces do
			local bt, ev = huge, nil

			-- جدران
			if dx > 1e-7 or dx < -1e-7 then
				local wx = (dx > 0) and Hx or -Hx
				local t = (wx - px) / dx
				if t < 0 then t = 0 end
				if t < bt and xWallOk(py + dy * t) then bt, ev = t, EV_WX end
			end
			if dy > 1e-7 or dy < -1e-7 then
				local wz = (dy > 0) and Hz or -Hz
				local t = (wz - py) / dy
				if t < 0 then t = 0 end
				if t < bt and zWallOk(px + dx * t) then bt, ev = t, EV_WZ end
			end

			-- كرات
			for k = 1, nObs do
				local q = obstacles[k]
				local fx, fy = px - q.x, py - q.y
				local bb = fx * dx + fy * dy
				local c = fx * fx + fy * fy - r2sq
				local disc = bb * bb - c
				if disc >= 0 then
					local t = -bb - sqrt(disc)
					if t > 1e-4 and t < bt then bt, ev = t, { k = "ball", q = q } end
				end
			end

			-- أطراف الحافات + فم الجيب
			for k = 1, np do
				local pk = pockets[k]
				for n = 1, 2 do
					local nx, ny
					if n == 1 then nx, ny = pk.ax, pk.ay else nx, ny = pk.bx, pk.by end
					local fx, fy = px - nx, py - ny
					local bb = fx * dx + fy * dy
					local c = fx * fx + fy * fy - RNsq
					if c > 0 and bb < 0 then
						local disc = bb * bb - c
						if disc >= 0 then
							local t = -bb - sqrt(disc)
							if t >= 0 and t < bt then
								bt, ev = t, { k = "jaw", pk = pk, nose = (n == 1) and pk.a or pk.b }
							end
						end
					end
				end
				local denom = dx * pk.ey - dy * pk.ex
				if abs(denom) > 1e-9 then
					local wx, wy = pk.ax - px, pk.ay - py
					local t = (wx * pk.ey - wy * pk.ex) / denom
					local u = (wx * dy - wy * dx) / denom
					if t >= 0 and u >= 0 and u <= 1 and t < bt then bt, ev = t, { k = "pocket", pk = pk } end
				end
			end

			local kind, t
			if (not ev) or bt > remaining then
				kind, t = "end", remaining
			else
				kind, t = ev.k, bt
			end

			local bx, by = px + dx * t, py + dy * t
			segs[#segs + 1] = { a = Vector2.new(px, py), b = Vector2.new(bx, by), i = i, kind = kind }
			remaining = remaining - t

			if kind == "ball" then
				hit = { ghost = Vector2.new(bx, by), ball = ev.q, dirIn = Vector2.new(dx, dy) }
				break
			elseif kind == "pocket" then
				local pk = ev.pk
				local clear = huge
				local d1 = abs(dx * (pk.ay - py) - dy * (pk.ax - px))
				local d2 = abs(dx * (pk.by - py) - dy * (pk.bx - px))
				clear = (d1 < d2 and d1 or d2) - RN
				hit = { pocket = pk.c, pk = pk, clear = clear, sure = clear >= margin }
				break
			elseif kind == "jaw" then
				hit = { jaw = true, pk = ev.pk, nose = ev.nose }
				break
			elseif kind == "end" then
				break
			else
				if ev.axis == "x" then dx = -dx else dy = -dy end
				px, py = bx, by
			end
		end
		return segs, hit
	end
end
--[[PHYS_END]]

local function distPtSeg(p, a, b)
	local ab = b - a
	local l2 = ab:Dot(ab)
	if l2 < 1e-9 then return (p - a).Magnitude end
	local t = math.clamp((p - a):Dot(ab) / l2, 0, 1)
	return (p - (a + ab * t)).Magnitude
end

local function nearPocket(segs, pockets)
	for _, s in ipairs(segs) do
		for _, pk in ipairs(pockets) do
			if distPtSeg(pk.c, s.a, s.b) < 0.9 then return true end
		end
	end
	return false
end

-- المسارات الجاهزة (تُبنى مرة وتُعاد عند تغيّر الإعدادات/الطاولة)
local tracerCache = {}
local function getTracer(cloth)
	local FX = cloth.Size.X / 2 - CFG.Cushion  -- وجه الحافة (كرة = لامس)
	local FZ = cloth.Size.Z / 2 - CFG.Cushion
	local r = CFG.BallR
	local ps, pk = CFG.PocketScale, CFG.Pockets
	local c = tracerCache[cloth]
	if c and c.FX == FX and c.FZ == FZ and c.r == r and c.ps == ps and c.pk == pk then return c end
	local tc = CORNER_MOUTH * ps / sqrt(2)
	local hs = SIDE_MOUTH * ps / 2
	local longX = FX >= FZ
	local pockets = pk and buildPockets(FX, FZ, tc, hs, longX) or {}
	c = {
		FX = FX, FZ = FZ, r = r, ps = ps, pk = pk,
		Hx = FX - r, Hz = FZ - r, pockets = pockets,
	}
	c.trace = makeTrace({
		Hx = c.Hx, Hz = c.Hz, FX = FX, FZ = FZ, r = r, RN = r + NOSE_R,
		tc = tc, hs = hs, longX = longX, pockets = pockets, margin = EDGE_MARGIN,
	})
	tracerCache[cloth] = c
	return c
end

local function predict(ctx, dir3)
	local cloth = ctx.cloth
	local origin, ux, uz = frameOf(cloth)
	if not origin then return nil end
	local T = getTracer(cloth)
	local Hx, Hz = T.Hx, T.Hz
	if Hx < 1 or Hz < 1 then return nil end
	local trace = T.trace
	local y = ctx.cue.Position.Y

	local function to2(p)
		local d = p - origin
		return Vector2.new(d:Dot(ux), d:Dot(uz))
	end
	local function to3(v)
		local p = origin + ux * v.X + uz * v.Y
		return Vector3.new(p.X, y, p.Z)
	end

	local p0 = to2(ctx.cue.Position)
	local d2 = Vector2.new(dir3:Dot(ux), dir3:Dot(uz))
	if d2.Magnitude < 1e-4 then return nil end
	d2 = d2.Unit
	local diag = 2 * sqrt(Hx * Hx + Hz * Hz)

	local obs = {}
	local halfX, halfZ = cloth.Size.X / 2 + 0.5, cloth.Size.Z / 2 + 0.5
	for _, b in ipairs(ctx.kids) do
		if b ~= ctx.cue and b.Parent and b.Transparency < 0.95 then
			local bp = b.Position
			local q = to2(bp)
			if math.abs(q.X) <= halfX and math.abs(q.Y) <= halfZ and math.abs(bp.Y - y) < 0.6 then
				obs[#obs + 1] = { pos = q, part = b, x = q.X, y = q.Y }
			end
		end
	end

	local pockets = T.pockets
	local segs, hit = trace(p0, d2, obs, CFG.Bounces, diag * (CFG.Bounces + 1) * 1.2)
	local pred = {
		segs = segs, hit = hit, to2 = to2, to3 = to3, p0 = p0, d2 = d2,
		obs = obs, pockets = pockets, diag = diag,
	}

	if hit and hit.ball and CFG.ObjPath then
		local q = hit.ball.pos
		local n = q - hit.ghost
		if n.Magnitude > 1e-4 then
			n = n.Unit
			local others = {}
			for _, o in ipairs(obs) do
				if o ~= hit.ball then others[#others + 1] = o end
			end
			hit.objSegs, hit.objHit = trace(q, n, others, CFG.ObjBounces, diag * 1.5 * CFG.LenMul)
			local din = hit.dirIn
			local tang = din - n * din:Dot(n)
			if tang.Magnitude > 0.08 then
				hit.cueSegs, hit.cueHit = trace(hit.ghost, tang.Unit, others, CFG.AfterBounces, diag * CFG.LenMul)
			end
		end
	end

	-- الحكم النهائي (للـ HUD والخريطة)
	local V = { kind = "none" }
	if hit then
		if hit.pocket then
			V.kind = hit.sure and "scratch" or "scratchEdge"
			V.pk, V.clear = hit.pk, hit.clear
		elseif hit.jaw then
			V.kind, V.pk = "cueJaw", hit.pk
		elseif hit.ball then
			local bi = ballInfo(hit.ball.part)
			V.kind, V.bi, V.label = "hit", bi, ballLabel(hit.ball.part, bi)
			local oh = hit.objHit
			if oh and oh.pocket then
				V.kind = oh.sure and "pocket" or "edge"
				V.pk, V.clear = oh.pk, oh.clear
			elseif oh and oh.jaw then
				V.kind, V.pk = "jaw", oh.pk
			elseif hit.objSegs and nearPocket(hit.objSegs, pockets) then
				V.close = true
			end
			local ch = hit.cueHit
			if ch and ch.pocket then V.cueScratch = ch.sure and "sure" or "edge" end
		end
	end
	pred.verdict = V
	return pred
end

--=========================================================
-- الرسم
--=========================================================
local COL_RED = Color3.fromRGB(255, 70, 70)
local COL_GREEN = Color3.fromRGB(60, 255, 120)
local COL_AMBER = Color3.fromRGB(255, 200, 40)
local COL_ORANGE = Color3.fromRGB(255, 140, 60)
local COL_LIME = Color3.fromRGB(150, 255, 60)

local function verdictColor(V)
	local k = V.kind
	if k == "pocket" then return COL_GREEN end
	if k == "edge" or k == "scratchEdge" then return COL_AMBER end
	if k == "scratch" then return COL_RED end
	return COL_ORANGE
end

local function fadeOf(base, i)
	local v = base + CFG.Fade * i
	if v > 0.5 then v = 0.5 end
	return v
end

local function pushPath(to3, segs, col, thick, base, stripe)
	local lc, cs = lineCol(col)
	for _, s in ipairs(segs) do
		local a, b = to3(s.a), to3(s.b)
		pushLine(a, b, lc, thick, fadeOf(base, s.i), cs)
		if stripe then pushLine(a, b, WHITE, math.max(1, thick - 2), 0.1, nil) end
	end
end

local function bounceMarks(to3, segs, col, withEnd)
	local r = CFG.BallR
	for idx, s in ipairs(segs) do
		if s.kind == "wall" then
			drawCircle(to3(s.b), r * 0.9, col, 1.5, 0.1)
		end
		if withEnd and idx == #segs and s.kind ~= "pocket" then
			drawCircle(to3(s.b), r, col, 2.5, 0)
		end
	end
end

local function pocketFx(pred, pk, col, text)
	local p3 = pred.to3(pk.c)
	local pulse = 1 + 0.15 * math.sin(os.clock() * 7)
	drawCircle(p3, pk.R * pulse, col, 3, 0)
	drawCircle(p3, pk.R * 0.55, col, 2, 0.2)
	tagWorld, tagText, tagCol = p3, text, col
end

local function jawFx(pred, nose, text)
	local p3 = pred.to3(nose)
	drawCircle(p3, CFG.BallR * 0.8, COL_ORANGE, 3, 0)
	tagWorld, tagText, tagCol = p3, text, COL_ORANGE
end

local function render(pred)
	local to3 = pred.to3
	local V = pred.verdict

	if CFG.ShowPockets then
		for _, pk in ipairs(pred.pockets) do
			drawCircle(to3(pk.c), pk.R, WHITE, 1, 0.65)
			drawCircle(to3(pk.a), 0.09, COL_LIME, 1.5, 0.05)
			drawCircle(to3(pk.b), 0.09, COL_LIME, 1.5, 0.05)
		end
	end

	-- مسار البيضاء (أبيض ، يخفت قليلاً مع كل ارتداد)
	for _, s in ipairs(pred.segs) do
		pushLine(to3(s.a), to3(s.b), WHITE, CFG.Thick, fadeOf(0.02, s.i), BLACK)
	end
	bounceMarks(to3, pred.segs, WHITE, false)

	local h = pred.hit
	if not h then return end

	if h.pocket then
		if h.sure then
			pocketFx(pred, h.pk, COL_RED, "⚠ فاول")
		else
			pocketFx(pred, h.pk, COL_AMBER, "⚠ فاول؟ (حافة)")
		end
		return
	end
	if h.jaw then
		jawFx(pred, h.nose, "✖ تضرب الحافة")
		return
	end

	if h.ball then
		local bi = ballInfo(h.ball.part)
		if CFG.Ghost then drawCircle(to3(h.ghost), CFG.BallR, WHITE, 2, 0) end
		if h.cueSegs then
			for _, s in ipairs(h.cueSegs) do
				pushLine(to3(s.a), to3(s.b), WHITE, math.max(2, CFG.Thick - 1), fadeOf(0.25, s.i), BLACK)
			end
			bounceMarks(to3, h.cueSegs, WHITE, false)
		end
		if h.objSegs then
			pushPath(to3, h.objSegs, bi.col, CFG.Thick, 0.02, bi.stripe)
			bounceMarks(to3, h.objSegs, (lineCol(bi.col)), true)
			local oh = h.objHit
			if oh and oh.ball and CFG.Ghost then
				drawCircle(to3(oh.ghost), CFG.BallR, (lineCol(bi.col)), 1.5, 0.2)
			end
		end
		local oh = h.objHit
		if V.kind == "pocket" then
			pocketFx(pred, V.pk, COL_GREEN, "✔ دخول")
		elseif V.kind == "edge" then
			pocketFx(pred, V.pk, COL_AMBER, "◐ حافة")
		elseif V.kind == "jaw" and oh and oh.nose then
			jawFx(pred, oh.nose, "✖ تضرب الحافة")
		end
		if V.cueScratch and h.cueHit and h.cueHit.pk then
			if V.cueScratch == "sure" then
				pocketFx(pred, h.cueHit.pk, COL_RED, "⚠ فاول")
			else
				pocketFx(pred, h.cueHit.pk, COL_AMBER, "⚠ فاول؟ (حافة)")
			end
		end
	end
end

--=========================================================
-- الخريطة العلوية
--=========================================================
local function mapSetup(cloth)
	local hx, hz = cloth.Size.X / 2, cloth.Size.Z / 2
	local k = (CFG.MapRot + ((hx < hz) and 1 or 0)) % 4
	local ex, ez = hx, hz
	if k % 2 == 1 then ex, ez = hz, hx end
	local W = MAP_W[CFG.MapSize] or 150
	local pad = 8
	local scale = (W - 2 * pad) / (2 * ex)
	local H = 2 * ez * scale + 2 * pad
	local function map(v)
		local x, z = v.X, v.Y
		local rx, rz
		if k == 0 then rx, rz = x, z
		elseif k == 1 then rx, rz = -z, x
		elseif k == 2 then rx, rz = -x, -z
		else rx, rz = z, -x end
		return W / 2 + rx * scale, H / 2 + rz * scale
	end
	return map, W, H, scale
end

local function mapPosition(W, H)
	if CFG.MapCustom then
		local vp = gui.AbsoluteSize
		local x = math.clamp(CFG.MapCustom[1], 0, math.max(0, vp.X - W))
		local y = math.clamp(CFG.MapCustom[2], 0, math.max(0, vp.Y - H))
		return UDim2.fromOffset(x, y)
	end
	local p = CFG.MapPos
	if p == 1 then return UDim2.new(1, -W - 130, 0, 76) end
	if p == 2 then return UDim2.new(0, 64, 0, 80) end
	if p == 3 then return UDim2.new(1, -W - 8, 1, -H - 8) end
	return UDim2.new(0, 8, 1, -H - 8)
end

local function setMapVisible(v)
	if mm.Visible ~= v then mm.Visible = v end
end

local function renderMap(ctx, pred)
	if not CFG.MiniMap then
		setMapVisible(false)
		return
	end
	local map, W, H, scale = mapSetup(ctx.cloth)
	setMapVisible(true)
	if mmState.W ~= W or mmState.H ~= H then
		mmState.W, mmState.H = W, H
		mm.Size = UDim2.fromOffset(W, H)
	end
	local pos = mapPosition(W, H)
	if mmState.pos ~= pos then
		mmState.pos = pos
		mm.Position = pos
	end
	mmN.l, mmN.d = 0, 0
	local V = pred.verdict
	local rr = math.max(3, CFG.BallR * scale)

	for _, pk in ipairs(pred.pockets) do
		local x, y = map(pk.c)
		local hl = (V.pk == pk)
		local sc, sth
		if hl then sc, sth = verdictColor(V), 3 end
		mmDot(x, y, math.max(4, pk.R * scale * (hl and 1.0 or 0.7)), Color3.fromRGB(8, 8, 8), sc, sth, 0)
	end

	for _, o in ipairs(pred.obs) do
		local x, y = map(o.pos)
		local bi = ballInfo(o.part)
		mmDot(x, y, rr, bi.col, WHITE, 1, 0)
		if bi.stripe then mmDot(x, y, rr * 0.5, WHITE, nil, 0, 0) end
	end

	-- مسار البيضاء
	for _, s in ipairs(pred.segs) do
		local ax, ay = map(s.a)
		local bx, by = map(s.b)
		mmLine(ax, ay, bx, by, WHITE, 2, fadeOf(0.05, s.i))
	end
	local h = pred.hit
	if h and h.ball then
		local gx, gy = map(h.ghost)
		mmDot(gx, gy, rr, nil, WHITE, 1.5, 1)
		local bi = ballInfo(h.ball.part)
		local lc = lineCol(bi.col)
		if h.cueSegs then
			for _, s in ipairs(h.cueSegs) do
				local ax, ay = map(s.a)
				local bx, by = map(s.b)
				mmLine(ax, ay, bx, by, WHITE, 1.5, fadeOf(0.3, s.i))
			end
		end
		if h.objSegs then
			for _, s in ipairs(h.objSegs) do
				local ax, ay = map(s.a)
				local bx, by = map(s.b)
				mmLine(ax, ay, bx, by, lc, 3, fadeOf(0, s.i))
			end
			local last = h.objSegs[#h.objSegs]
			if last and last.kind ~= "pocket" then
				local ex, ey = map(last.b)
				mmDot(ex, ey, rr, nil, lc, 2, 1)
			end
		end
	end
	-- البيضاء
	local cx, cy = map(pred.p0)
	mmDot(cx, cy, rr, WHITE, BLACK, 1, 0)
	mmFinish()
end

--=========================================================
-- HUD
--=========================================================
local function setHud(text, bg)
	if hudState.text ~= text then
		hudState.text = text
		hud.Text = text
	end
	if hudState.bg ~= bg then
		hudState.bg = bg
		hud.BackgroundColor3 = bg
	end
	if not hudState.vis then
		hudState.vis = true
		hud.Visible = true
	end
end

local function renderHUD(pred)
	if not CFG.HUD then
		if hudState.vis then
			hudState.vis = false
			hud.Visible = false
		end
		return
	end
	local V = pred.verdict
	local k = V.kind
	local grey = Color3.fromRGB(38, 38, 46)
	local text, bg
	if k == "scratch" then
		text, bg = "⚠ تحذير: البيضاء ستدخل الجيب (فاول)", Color3.fromRGB(190, 45, 45)
	elseif k == "scratchEdge" then
		text, bg = "⚠ البيضاء على حافة الجيب — قد تدخل (فاول؟)", Color3.fromRGB(190, 120, 20)
	elseif k == "cueJaw" then
		text, bg = "✖ البيضاء تضرب حافة الجيب (لن تدخل)", grey
	elseif k == "pocket" then
		text, bg = "✔ الكرة " .. V.label .. " تدخل الجيب", Color3.fromRGB(28, 150, 78)
	elseif k == "edge" then
		text, bg = "◐ الكرة " .. V.label .. " على حافة الجيب (قد تدور وتخرج)", Color3.fromRGB(190, 135, 20)
	elseif k == "jaw" then
		text, bg = "✖ الكرة " .. V.label .. " تضرب حافة الجيب ولن تدخل", Color3.fromRGB(150, 80, 30)
	elseif k == "hit" then
		text = "✖ لن تدخل — تصطدم بالكرة " .. V.label .. (V.close and " (قريبة من جيب)" or "")
		bg = grey
	else
		text, bg = "لا تلامس أي كرة", grey
	end
	if V.cueScratch == "sure" then
		text = text .. "  ⚠ والبيضاء تدخل بعدها"
	elseif V.cueScratch == "edge" then
		text = text .. "  ⚠ والبيضاء قد تدخل بعدها"
	end
	setHud(text, bg)
end

local function hideOverlays()
	if hudState.vis then
		hudState.vis = false
		hud.Visible = false
	end
	if mm.Visible then mm.Visible = false end
	if tagState.vis then
		tagState.vis = false
		tag.Visible = false
	end
end

--=========================================================
-- DIAG: تسجيل 25 ثانية (بدون hook)
--=========================================================
local DIAG = {
	on = false, t0 = 0, busy = false, shots = 0, moving = false, stillT = 0,
	remote = {}, trackTxt = {}, lastPredText = nil,
	lastCtx = nil, lastCtxT = 0, stickText = nil, lastP = nil,
	bpos = {}, bser = {}, gone = {}, prevSnap = nil, startSnaps = {},
}
local diagBtn

local function logRemote(store, name, a)
	local lst = store[name]
	if not lst then lst = { n = 0, first = {}, last = {} } store[name] = lst end
	lst.n = lst.n + 1
	local parts = {}
	for i = 1, math.min(a.n, 8) do parts[#parts + 1] = sum(a[i]) end
	local line = string.format("%.2fs (%s)", os.clock() - DIAG.t0, table.concat(parts, " ; "))
	if #lst.first < 5 then lst.first[#lst.first + 1] = line end
	lst.last[#lst.last + 1] = line
	if #lst.last > 3 then table.remove(lst.last, 1) end
end

do
	local NET = RS:FindFirstChild("Net")
	local names = { "AimBroadcast", "ShotResult", "ShotRejected", "TableState", "ShotFired",
		"MatchAction", "MatchFeedback" }
	for _, name in ipairs(names) do
		local rm = NET and NET:FindFirstChild(name)
		if rm and (rm:IsA("RemoteEvent") or rm:IsA("UnreliableRemoteEvent")) then
			track(rm.OnClientEvent:Connect(function(...)
				if not DIAG.on then return end
				pcall(logRemote, DIAG.remote, name, table.pack(...))
			end))
		end
	end
end

local function describePred(pred, how)
	local parts = { "src=" .. tostring(how), "p0=" .. fmt2(pred.p0), "dir=" .. fmt2(pred.d2) }
	for i, s in ipairs(pred.segs) do
		parts[#parts + 1] = string.format("seg%d %s %s->%s", i - 1, s.kind, fmt2(s.a), fmt2(s.b))
	end
	local V = pred.verdict
	parts[#parts + 1] = "verdict=" .. tostring(V.kind) .. " " .. tostring(V.label)
		.. (V.clear and string.format(" clear=%.3f", V.clear) or "")
	local h = pred.hit
	if h and h.ball then
		parts[#parts + 1] = "objBall=" .. h.ball.part.Name .. " at " .. fmt2(h.ball.pos) .. " ghost=" .. fmt2(h.ghost)
		if h.objSegs then
			for i, s in ipairs(h.objSegs) do
				parts[#parts + 1] = string.format("obj%d %s %s->%s", i - 1, s.kind, fmt2(s.a), fmt2(s.b))
			end
		end
	end
	return table.concat(parts, " | ")
end

local function describeStick(stick, cuePos)
	local L = {}
	L[#L + 1] = "stick: " .. stick:GetFullName() .. " (" .. stick.ClassName .. ")"
	local h, cen, ratio = stickAxis(stick)
	L[#L + 1] = "  axis: " .. (h and sum(h) or "nil") .. " center-cue: " .. (cen and sum(cen - cuePos) or "nil")
		.. " elong: " .. tostring(ratio)
	local n = 0
	for _, p in ipairs(stick:GetDescendants()) do
		if p:IsA("BasePart") then
			n = n + 1
			if n > 30 then L[#L + 1] = "  ..." break end
			L[#L + 1] = string.format("  %s (%s) size=%s off=%s tr=%.2f", p.Name, p.ClassName,
				sum(p.Size), sum(p.Position - cuePos), p.Transparency)
		end
	end
	return table.concat(L, "\n")
end

local function diagTick(ctx, pred, how)
	DIAG.lastCtx, DIAG.lastCtxT = ctx, os.clock()
	if ctx.stick and not DIAG.stickText then
		local ok, txt = pcall(describeStick, ctx.stick, ctx.cue.Position)
		DIAG.stickText = ok and txt or ("describeStick error: " .. tostring(txt))
	end
	if pred then DIAG.lastPredText = describePred(pred, how) end
end

local function snapText(snap)
	if not snap then return "?" end
	local L = {}
	for name, p in pairs(snap) do
		L[#L + 1] = string.format("%s(%.3f,%.3f)", name, p.X, p.Y)
	end
	table.sort(L)
	return table.concat(L, " ")
end

local function diagTrack(ctx, dt)
	local origin, ux, uz = frameOf(ctx.cloth)
	if not origin then return end
	local now = os.clock() - DIAG.t0

	-- حركة كل الكرات + من اختفى (دخل جيباً)
	local cur, present = {}, {}
	for _, b in ipairs(ctx.folder:GetChildren()) do
		if b:IsA("BasePart") then
			local d = b.Position - origin
			local p = Vector2.new(d:Dot(ux), d:Dot(uz))
			present[b.Name] = true
			cur[b.Name] = p
			local last = DIAG.bpos[b.Name]
			if last and (p - last).Magnitude > 0.01 then
				local lst = DIAG.bser[b.Name]
				if not lst then
					lst = {}
					DIAG.bser[b.Name] = lst
				end
				if #lst < 1500 then lst[#lst + 1] = { now, p.X, p.Y } end
			end
			if b.Transparency >= 0.95 and not DIAG.gone[b.Name] then
				DIAG.gone[b.Name] = string.format("%.2fs hidden at (%.3f, %.3f)", now, p.X, p.Y)
			end
		end
	end
	for name, p in pairs(DIAG.bpos) do
		if not present[name] and not DIAG.gone[name] then
			DIAG.gone[name] = string.format("%.2fs removed, last seen (%.3f, %.3f)", now, p.X, p.Y)
		end
	end
	DIAG.bpos = cur

	-- البيضاء: اكتشاف بداية الضربة
	local p = cur[ctx.cue.Name]
	if p then
		local last = DIAG.lastP
		if last then
			if (p - last).Magnitude > 0.01 then
				if not DIAG.moving then
					DIAG.moving = true
					DIAG.shots = DIAG.shots + 1
					DIAG.startSnaps[DIAG.shots] = DIAG.prevSnap
					DIAG.trackTxt[#DIAG.trackTxt + 1] = string.format("--- shot %d starts | aim before shot: %s",
						DIAG.shots, tostring(DIAG.lastPredText))
				end
				DIAG.stillT = 0
				if #DIAG.trackTxt < 1500 then
					DIAG.trackTxt[#DIAG.trackTxt + 1] = string.format("%.2f %.3f %.3f", now, p.X, p.Y)
				end
			else
				DIAG.stillT = DIAG.stillT + dt
				if DIAG.moving and DIAG.stillT > 0.6 then DIAG.moving = false end
			end
		end
		DIAG.lastP = p
	end
	DIAG.prevSnap = cur
end

local function thinSeries(pts, maxN)
	if #pts <= maxN then return pts end
	local keep = { pts[1] }
	local stp = math.max(1, math.ceil(#pts / (maxN * 0.6)))
	for i = 2, #pts - 1 do
		local a, b, c = pts[i - 1], pts[i], pts[i + 1]
		local v1x, v1z = b[2] - a[2], b[3] - a[3]
		local v2x, v2z = c[2] - b[2], c[3] - b[3]
		local m1 = sqrt(v1x * v1x + v1z * v1z)
		local m2 = sqrt(v2x * v2x + v2z * v2z)
		local turn = false
		if m1 > 1e-4 and m2 > 1e-4 then
			turn = (v1x * v2x + v1z * v2z) / (m1 * m2) < 0.985
		end
		if turn or i % stp == 0 then keep[#keep + 1] = b end
	end
	keep[#keep + 1] = pts[#pts]
	return keep
end

local function finishDiag()
	DIAG.on = false
	local L = {}
	local function add(s) L[#L + 1] = s end
	add("=== C8 AIMLINE DIAG v2.2 ===")
	local exec = "?"
	if typeof(identifyexecutor) == "function" then
		local ok, n = pcall(identifyexecutor)
		if ok then exec = tostring(n) end
	end
	add(string.format("PlaceId=%s | exec=%s | shots recorded=%d", tostring(game.PlaceId), exec, DIAG.shots))
	add(string.format("CFG: bounces=%d obj=%d after=%d len=%.2f source=%s cushion=%.2f ballR=%.2f pocketScale=%.2f",
		CFG.Bounces, CFG.ObjBounces, CFG.AfterBounces, CFG.LenMul, SOURCES[CFG.Source],
		CFG.Cushion, CFG.BallR, CFG.PocketScale))
	add(string.format("pocket model: cornerMouth=%.3f sideMouth=%.3f noseR=%.3f edgeMargin=%.3f",
		CORNER_MOUTH, SIDE_MOUTH, NOSE_R, EDGE_MARGIN))
	local nt = {}
	for tid, ok in pairs(netTrust) do nt[#nt + 1] = tostring(tid) .. "=" .. tostring(ok) end
	add("net aim validated vs stick: " .. (#nt > 0 and table.concat(nt, ",") or "NO"))
	local cl = {}
	for tid, c in pairs(calib) do
		if c.has then cl[#cl + 1] = string.format("%s=%+.2f°", tostring(tid), math.deg(c.bias)) end
	end
	add("stick<->net bias: " .. (#cl > 0 and table.concat(cl, ",") or "none yet"))
	local sc = {}
	for _, s in ipairs(stickCands) do sc[#sc + 1] = s:GetFullName() end
	add("stick candidates: " .. (#sc > 0 and table.concat(sc, " ; ") or "NONE"))

	local ctx = DIAG.lastCtx
	if ctx and ctx.cloth and ctx.cloth.Parent then
		local origin, ux, uz = frameOf(ctx.cloth)
		add(string.format("table %s | cloth pos=%s size=%s", tostring(ctx.num), sum(ctx.cloth.Position), sum(ctx.cloth.Size)))
		if origin then
			add(string.format("axes: ux=(%.3f, %.3f) uz=(%.3f, %.3f)", ux.X, ux.Z, uz.X, uz.Z))
			local bl = {}
			for _, b in ipairs(ctx.folder:GetChildren()) do
				if b:IsA("BasePart") then
					local d = b.Position - origin
					local bi = ballInfo(b)
					bl[#bl + 1] = string.format("%s(%.2f,%.2f)#%s", b.Name, d:Dot(ux), d:Dot(uz), tostring(bi.num))
				end
			end
			add("balls now (table-local x,z): " .. table.concat(bl, " "))
		end
		local tc, n = {}, 0
		for _, c in ipairs(ctx.tbl:GetDescendants()) do
			n = n + 1
			if n > 40 then tc[#tc + 1] = "..." break end
			if c:IsA("BasePart") then
				tc[#tc + 1] = string.format("%s(%s) %s", c.Name, c.ClassName, sum(c.Size))
			else
				tc[#tc + 1] = c.Name .. "(" .. c.ClassName .. ")"
			end
		end
		add("table parts: " .. table.concat(tc, " ; "))
	else
		add("no table context captured")
	end
	add("")
	add(DIAG.stickText or "no cue stick captured")
	add("")
	add("--- remotes (server -> client) ---")
	for name, l in pairs(DIAG.remote) do
		add(string.format("[%s] n=%d", name, l.n))
		for _, s in ipairs(l.first) do add("  first: " .. s) end
		for _, s in ipairs(l.last) do add("  last : " .. s) end
	end
	add("")
	for i = 1, DIAG.shots do
		add(string.format("shot %d start positions (table-local): %s", i, snapText(DIAG.startSnaps[i])))
	end
	add("")
	add("--- cue ball real path (t x z, table-local) ---")
	local tt = DIAG.trackTxt
	local stp = math.max(1, math.ceil(#tt / 160))
	for i = 1, #tt do
		local s = tt[i]
		if s:sub(1, 3) == "---" or (i % stp == 0) then add(s) end
	end
	add("")
	add("--- all balls that moved (t,x,z table-local, thinned) ---")
	local names = {}
	for name in pairs(DIAG.bser) do names[#names + 1] = name end
	table.sort(names)
	for _, name in ipairs(names) do
		local pts = thinSeries(DIAG.bser[name], name == "CueBall" and 160 or 110)
		local out = {}
		for _, q in ipairs(pts) do out[#out + 1] = string.format("%.2f,%.2f,%.2f", q[1], q[2], q[3]) end
		add(name .. ": " .. table.concat(out, " "))
	end
	add("")
	add("--- balls that vanished (pocketed?) ---")
	for name, s in pairs(DIAG.gone) do add(name .. ": " .. s) end
	add("=== END ===")

	local text = table.concat(L, "\n")
	for i = 1, #text, 3000 do print(text:sub(i, i + 2999)) end
	local clip = setclipboard or toclipboard
	local copied = false
	if clip then copied = (pcall(clip, text)) end
	if typeof(writefile) == "function" then pcall(writefile, "crazy8_aimline_diag.txt", text) end
	if diagBtn then
		diagBtn.Text = copied and "  DIAG: تم النسخ ✔ (الصقه لي)" or "  DIAG: انتهى (انظر الـ Console)"
	end
end

local function startDiag()
	if DIAG.on then
		finishDiag()
		return
	end
	DIAG.on = true
	DIAG.t0 = os.clock()
	DIAG.remote, DIAG.trackTxt = {}, {}
	DIAG.shots, DIAG.moving, DIAG.stillT, DIAG.lastP = 0, false, 0, nil
	DIAG.stickText = nil
	DIAG.bpos, DIAG.bser, DIAG.gone, DIAG.prevSnap, DIAG.startSnaps = {}, {}, {}, nil, {}
	task.spawn(function()
		local total = 25
		while Running and DIAG.on and (os.clock() - DIAG.t0) < total do
			if diagBtn then
				diagBtn.Text = string.format("  REC %ds: صوّب وارمِ (اضغط للإنهاء)",
					math.ceil(total - (os.clock() - DIAG.t0)))
			end
			task.wait(0.4)
		end
		if Running and DIAG.on then finishDiag() end
	end)
end

--=========================================================
-- القائمة
--=========================================================
local ROW_BG = Color3.fromRGB(34, 34, 40)
local ACCENT = Color3.fromRGB(0, 180, 160)

local function makeDraggable(handle, target, onTap)
	local startPos, startUdim, moved, active
	handle.InputBegan:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			active, startPos, startUdim, moved = i, i.Position, target.Position, false
		end
	end)
	track(UIS.InputChanged:Connect(function(i)
		if not active then return end
		local isSame = (i == active)
			or (active.UserInputType == Enum.UserInputType.MouseButton1
				and i.UserInputType == Enum.UserInputType.MouseMovement)
		if isSame then
			local d = i.Position - startPos
			if d.Magnitude > 8 then moved = true end
			if moved then
				target.Position = UDim2.fromOffset(startUdim.X.Offset + d.X, startUdim.Y.Offset + d.Y)
			end
		end
	end))
	track(UIS.InputEnded:Connect(function(i)
		if active and (i == active or (active.UserInputType == Enum.UserInputType.MouseButton1
			and i.UserInputType == Enum.UserInputType.MouseButton1)) then
			if not moved and onTap then onTap() end
			active = nil
		end
	end))
end

local toggleBtn = Instance.new("TextButton")
toggleBtn.Size = UDim2.fromOffset(40, 40)
toggleBtn.Position = UDim2.fromOffset(12, 130)
toggleBtn.BackgroundColor3 = Color3.fromRGB(20, 20, 24)
toggleBtn.BackgroundTransparency = 0.15
toggleBtn.Text = "🎱"
toggleBtn.TextSize = 20
toggleBtn.AutoButtonColor = false
toggleBtn.ZIndex = 20
toggleBtn.Parent = gui
corner(toggleBtn, 10)
do
	local s = Instance.new("UIStroke")
	s.Color = ACCENT
	s.Thickness = 1.5
	s.Parent = toggleBtn
end

local miniLbl = Instance.new("TextLabel")
miniLbl.Size = UDim2.fromOffset(190, 14)
miniLbl.Position = UDim2.new(0, 0, 1, 3)
miniLbl.BackgroundColor3 = Color3.fromRGB(10, 10, 14)
miniLbl.BackgroundTransparency = 0.35
miniLbl.BorderSizePixel = 0
miniLbl.TextColor3 = Color3.fromRGB(255, 220, 120)
miniLbl.Font = Enum.Font.Code
miniLbl.TextSize = 10
miniLbl.TextXAlignment = Enum.TextXAlignment.Left
miniLbl.Text = " ..."
miniLbl.ZIndex = 20
miniLbl.Parent = toggleBtn
corner(miniLbl, 4)

local panel = Instance.new("ScrollingFrame")
panel.Size = UDim2.fromOffset(256, 380)
panel.CanvasSize = UDim2.new(0, 0, 0, 0)
panel.AutomaticCanvasSize = Enum.AutomaticSize.Y
panel.ScrollBarThickness = 4
panel.ScrollingDirection = Enum.ScrollingDirection.Y
panel.BackgroundColor3 = Color3.fromRGB(20, 20, 24)
panel.BackgroundTransparency = 0.05
panel.BorderSizePixel = 0
panel.Visible = false
panel.Active = true
panel.ZIndex = 20
panel.Parent = gui
corner(panel, 10)
do
	local s = Instance.new("UIStroke")
	s.Color = ACCENT
	s.Thickness = 1.5
	s.Parent = panel
	local lay = Instance.new("UIListLayout")
	lay.Padding = UDim.new(0, 4)
	lay.SortOrder = Enum.SortOrder.LayoutOrder
	lay.Parent = panel
	local pad = Instance.new("UIPadding")
	pad.PaddingTop, pad.PaddingBottom = UDim.new(0, 6), UDim.new(0, 6)
	pad.PaddingLeft, pad.PaddingRight = UDim.new(0, 6), UDim.new(0, 8)
	pad.Parent = panel
end

local statusLbl = Instance.new("TextLabel")
statusLbl.Size = UDim2.new(1, 0, 0, 44)
statusLbl.BackgroundTransparency = 1
statusLbl.TextColor3 = Color3.fromRGB(150, 220, 255)
statusLbl.Font = Enum.Font.Code
statusLbl.TextSize = 11
statusLbl.TextWrapped = true
statusLbl.TextXAlignment = Enum.TextXAlignment.Left
statusLbl.TextYAlignment = Enum.TextYAlignment.Top
statusLbl.Text = "..."
statusLbl.ZIndex = 21
statusLbl.Parent = panel

local refreshers = {}
local function addRow(getText, onClick, noRefresh)
	local b = Instance.new("TextButton")
	b.Size = UDim2.new(1, 0, 0, 28)
	b.BackgroundColor3 = ROW_BG
	b.TextColor3 = Color3.fromRGB(235, 235, 240)
	b.Font = Enum.Font.GothamBold
	b.TextSize = 12
	b.TextXAlignment = Enum.TextXAlignment.Left
	b.ZIndex = 21
	b.Parent = panel
	corner(b, 6)
	local function refresh() b.Text = "  " .. getText() end
	b.MouseButton1Click:Connect(function()
		onClick()
		if not noRefresh then refresh() end
	end)
	refresh()
	if not noRefresh then refreshers[#refreshers + 1] = refresh end
	return b
end

local function addStepper(getText, onMinus, onPlus)
	local holder = Instance.new("Frame")
	holder.Size = UDim2.new(1, 0, 0, 28)
	holder.BackgroundColor3 = ROW_BG
	holder.ZIndex = 21
	holder.Parent = panel
	corner(holder, 6)
	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, -80, 1, 0)
	lbl.Position = UDim2.new(0, 8, 0, 0)
	lbl.BackgroundTransparency = 1
	lbl.TextColor3 = Color3.fromRGB(235, 235, 240)
	lbl.Font = Enum.Font.GothamBold
	lbl.TextSize = 12
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.ZIndex = 22
	lbl.Parent = holder
	local function refresh() lbl.Text = getText() end
	refresh()
	refreshers[#refreshers + 1] = refresh
	local function mk(text, x, fn)
		local b = Instance.new("TextButton")
		b.Size = UDim2.new(0, 32, 0, 22)
		b.Position = UDim2.new(1, x, 0.5, -11)
		b.BackgroundColor3 = Color3.fromRGB(60, 60, 70)
		b.TextColor3 = WHITE
		b.Font = Enum.Font.GothamBold
		b.TextSize = 14
		b.Text = text
		b.ZIndex = 22
		b.Parent = holder
		corner(b, 5)
		b.MouseButton1Click:Connect(function()
			fn()
			refresh()
		end)
	end
	mk("-", -72, onMinus)
	mk("+", -36, onPlus)
end

local function onoff(v) return v and "ON" or "OFF" end
local function round2(v) return math.floor(v * 100 + 0.5) / 100 end

addRow(function() return "الخط: " .. onoff(CFG.Enabled) end, function() CFG.Enabled = not CFG.Enabled end)
addStepper(function() return "ارتدادات البيضاء: " .. CFG.Bounces end,
	function() CFG.Bounces = math.clamp(CFG.Bounces - 1, 1, 10) end,
	function() CFG.Bounces = math.clamp(CFG.Bounces + 1, 1, 10) end)
addStepper(function() return "ارتدادات الكرة المصدومة: " .. CFG.ObjBounces end,
	function() CFG.ObjBounces = math.clamp(CFG.ObjBounces - 1, 0, 8) end,
	function() CFG.ObjBounces = math.clamp(CFG.ObjBounces + 1, 0, 8) end)
addStepper(function() return "ارتدادات البيضاء بعد الاصطدام: " .. CFG.AfterBounces end,
	function() CFG.AfterBounces = math.clamp(CFG.AfterBounces - 1, 0, 6) end,
	function() CFG.AfterBounces = math.clamp(CFG.AfterBounces + 1, 0, 6) end)
addStepper(function() return string.format("طول الخطوط: x%.2f", CFG.LenMul) end,
	function() CFG.LenMul = math.clamp(round2(CFG.LenMul - 0.25), 0.5, 4) end,
	function() CFG.LenMul = math.clamp(round2(CFG.LenMul + 0.25), 0.5, 4) end)
addStepper(function() return "سمك الخط: " .. CFG.Thick end,
	function() CFG.Thick = math.clamp(CFG.Thick - 1, 1, 8) end,
	function() CFG.Thick = math.clamp(CFG.Thick + 1, 1, 8) end)
addRow(function() return "مصدر الاتجاه: " .. SOURCES[CFG.Source] end, function() CFG.Source = CFG.Source % #SOURCES + 1 end)
addRow(function() return "إطار الخطوط (إيقافه أسرع): " .. onoff(CFG.Outline) end, function() CFG.Outline = not CFG.Outline end)
addRow(function() return "كرة شبحية: " .. onoff(CFG.Ghost) end, function() CFG.Ghost = not CFG.Ghost end)
addRow(function() return "مسار الكرة المصدومة: " .. onoff(CFG.ObjPath) end, function() CFG.ObjPath = not CFG.ObjPath end)
addRow(function() return "كشف دخول الجيب: " .. onoff(CFG.Pockets) end, function() CFG.Pockets = not CFG.Pockets end)
addRow(function() return "إظهار فم الجيب وأطراف الحافة: " .. onoff(CFG.ShowPockets) end, function() CFG.ShowPockets = not CFG.ShowPockets end)
addStepper(function() return string.format("حجم فم الجيب: x%.2f", CFG.PocketScale) end,
	function() CFG.PocketScale = math.clamp(round2(CFG.PocketScale - 0.05), 0.5, 1.6) end,
	function() CFG.PocketScale = math.clamp(round2(CFG.PocketScale + 0.05), 0.5, 1.6) end)
addRow(function() return "الخريطة العلوية: " .. onoff(CFG.MiniMap) end, function() CFG.MiniMap = not CFG.MiniMap end)
addRow(function()
	return "مكان الخريطة: " .. (CFG.MapCustom and "مخصص (اسحبها)" or (CFG.MapPos .. "/4 (أو اسحبها)"))
end, function()
	CFG.MapCustom = nil
	CFG.MapPos = CFG.MapPos % 4 + 1
end)
addRow(function() return "حجم الخريطة: " .. CFG.MapSize .. "/" .. #MAP_W end, function() CFG.MapSize = CFG.MapSize % #MAP_W + 1 end)
addRow(function() return "تدوير الخريطة: " .. (CFG.MapRot * 90) .. "°" end, function() CFG.MapRot = (CFG.MapRot + 1) % 4 end)
addRow(function() return "لوحة النتيجة (HUD): " .. onoff(CFG.HUD) end, function() CFG.HUD = not CFG.HUD end)
addStepper(function() return string.format("هامش الجدار: %.2f", CFG.Cushion) end,
	function() CFG.Cushion = math.clamp(round2(CFG.Cushion - 0.02), 0, 1) end,
	function() CFG.Cushion = math.clamp(round2(CFG.Cushion + 0.02), 0, 1) end)

local testRow = addRow(function() return "اختبار الرسم (3 ثوانٍ)" end, function()
	testUntil = os.clock() + 3
end, true)
testRow.BackgroundColor3 = Color3.fromRGB(40, 100, 70)

diagBtn = addRow(function() return "DIAG: سجّل 25 ثانية وانسخ التقرير" end, function() startDiag() end, true)
diagBtn.BackgroundColor3 = Color3.fromRGB(70, 60, 110)

local closeBtn = addRow(function() return "إغلاق السكربت ✖" end, function()
	if env.C8Line_Kill then env.C8Line_Kill() end
end)
closeBtn.BackgroundColor3 = Color3.fromRGB(120, 45, 45)

local function openPanel(open)
	panel.Visible = open
	if open then
		local vp = gui.AbsoluteSize
		local h = math.clamp(vp.Y - 20, 150, 400)
		panel.Size = UDim2.fromOffset(256, h)
		local bp = toggleBtn.AbsolutePosition
		local px = bp.X + 46
		if px + 262 > vp.X then px = bp.X - 262 end
		local py = math.clamp(bp.Y, 4, math.max(4, vp.Y - h - 4))
		panel.Position = UDim2.fromOffset(math.max(4, px), py)
		for _, fn in ipairs(refreshers) do fn() end
	end
end
makeDraggable(toggleBtn, toggleBtn, function() openPanel(not panel.Visible) end)

--=========================================================
-- الحلقة الرئيسية (آخر الفريم، بعد الكاميرا)
--=========================================================
local statusT, errShown = 0, false
local lastStatus, lastMini = "", ""

local function setStatus(txt, dt, short)
	statusT = statusT + dt
	if statusT >= 0.25 then
		statusT = 0
		if panel.Visible and lastStatus ~= txt then
			lastStatus = txt
			statusLbl.Text = txt
		end
		local m = " " .. (short or txt):sub(1, 40)
		if lastMini ~= m then
			lastMini = m
			miniLbl.Text = m
		end
	end
end

local function step(dt)
	if not CFG.Enabled then
		hideOverlays()
		setStatus("الخط مُطفأ", dt)
		return
	end
	local ctx, why = pickContext()
	if not ctx then
		hideOverlays()
		setStatus(tostring(why), dt, "✖ " .. tostring(why))
		if DIAG.on and DIAG.lastCtx and DIAG.lastCtx.cue and DIAG.lastCtx.cue.Parent
			and (os.clock() - DIAG.lastCtxT) < 15 then
			diagTrack(DIAG.lastCtx, dt)
		end
		return
	end
	local dir3, how = aimDirection(ctx)
	if not dir3 then
		hideOverlays()
		setStatus("لا يمكن تحديد الاتجاه", dt)
		return
	end
	local pred = predict(ctx, dir3)
	if not pred then
		hideOverlays()
		setStatus("فشل حساب الطاولة", dt)
		return
	end
	render(pred)
	renderMap(ctx, pred)
	renderHUD(pred)

	local src = how
	if ctx.stick then src = how .. ":" .. ctx.stick.Name end
	if ctx.fallback and how:sub(1, 6) == "camera" then src = src .. " (العصا غير موجودة)" end
	local cal = calib[tonumber(ctx.num)]
	local calTxt = (cal and cal.has) and string.format(" | معايرة %+.1f°", math.deg(cal.bias)) or ""
	setStatus(string.format("طاولة %s | %s%s | مقاطع %d", tostring(ctx.num), src, calTxt, #pred.segs),
		dt, "✔ " .. src)
	if DIAG.on then
		diagTrack(ctx, dt)
		diagTick(ctx, pred, how)
	end
end

RunService:BindToRenderStep(BIND, Enum.RenderPriority.Last.Value, function(dt)
	if not Running then return end
	Camera = workspace.CurrentCamera
	if not Camera then return end
	drawn.l, drawn.c = 0, 0
	cmd.n = 0
	tagWorld = nil
	pcall(drawTest)
	local ok, err = pcall(step, dt)
	if not ok and not errShown then
		errShown = true
		warn("[C8AimLine] خطأ: " .. tostring(err))
		statusLbl.Text = "خطأ: " .. tostring(err):sub(1, 90)
		miniLbl.Text = " خطأ: " .. tostring(err):sub(1, 30)
	end
	pcall(flushLines)
	if tagWorld then
		local cf = Camera.CFrame
		if -(cf:PointToObjectSpace(tagWorld)).Z > NEAR then
			local p = Camera:WorldToViewportPoint(tagWorld)
			local x, y = floor(p.X + 0.5), floor(p.Y - 26 + 0.5)
			if tagState.x ~= x or tagState.y ~= y then
				tagState.x, tagState.y = x, y
				tag.Position = UDim2.fromOffset(x, y)
			end
			local txt = tagText or ""
			if tagState.text ~= txt then
				tagState.text = txt
				tag.Text = txt
			end
			local col = tagCol or WHITE
			if tagState.col ~= col then
				tagState.col = col
				tag.TextColor3 = col
			end
			if not tagState.vis then
				tagState.vis = true
				tag.Visible = true
			end
		elseif tagState.vis then
			tagState.vis = false
			tag.Visible = false
		end
	elseif tagState.vis then
		tagState.vis = false
		tag.Visible = false
	end
	endFrame()
end)

--=========================================================
-- إغلاق نظيف
--=========================================================
env.C8Line_Kill = function()
	if not Running then return end
	Running = false
	DIAG.on = false
	pcall(function() RunService:UnbindFromRenderStep(BIND) end)
	for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
	conns = {}
	pcall(function() gui:Destroy() end)
	env.C8Line_Kill = nil
	print("🎱 C8 AimLine closed")
end

print("🎱 Crazy8 AimLine V2.2 جاهز — اضغط زر 🎱 لفتح القائمة")
