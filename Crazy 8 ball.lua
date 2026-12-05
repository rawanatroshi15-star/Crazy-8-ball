--[[=========================================================
  🎱 Crazy 8 Ball — Aim Line + Bounce Prediction  (V2.1)
  - Overlay محلي فقط (لا يُرسل شيئاً للسيرفر)

  V2.1 (مقارنة بـ V2.0):
   1) نموذج جيب جديد بحافتين (Jaws) بدل دائرة:
        - طرفا الحافة (Nose) نقطتان لكل جيب بأبعاد الطاولة الرسمية
          (فم الزاوية 4.6 بوصة ، فم الجانب 5.1 بوصة ، مقياس اللعبة 0.16)
        - الكرة التي تمر قريباً من الحافة = "تضرب الحافة" بدل "تدخل"
        - الكرة الملاصقة للجدار نحو الزاوية تُرفض (كما يحدث فعلاً)
        - ✔ مؤكد / ◐ حافة (قد تدور وتخرج) / ✖ تضرب الحافة
      النقاط الخضراء الصغيرة على الطاولة = أطراف الحافة المحسوبة.
      يجب أن تقع فوق أطراف الحافة الحقيقية، وإلا غيّر "حجم فم الجيب".
   2) الاتجاه من زاوية اللعبة الحقيقية (AimBroadcast) بعد التحقق من
      موافقتها لاتجاه العصا (أقل من 6°)، وإلا يرجع للعصا ثم الكاميرا.
   3) الخريطة العلوية: أصغر افتراضياً + تُسحب بإصبعك لأي مكان.
   4) DIAG يسجّل حركة كل الكرات ومن اختفى (دخل جيباً) ومواضع البداية،
      لضبط شكل الجيب بدقة من بيانات حقيقية.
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

local BIND = "C8AimLine_V21"
local Running = true
local conns = {}
local function track(c) conns[#conns + 1] = c return c end
local atan2 = math.atan2 or function(y, x) return math.atan(y, x) end

--=========================================================
-- CONFIG
--=========================================================
local CFG = {
	Enabled = true,
	Bounces = 3,         -- ارتدادات البيضاء (1..6)
	ObjBounces = 2,      -- ارتدادات الكرة المصدومة (0..3)
	Source = 1,          -- 1 = AUTO (شبكة+عصا+كاميرا) ، 2 = العصا فقط ، 3 = الكاميرا
	Ghost = true,
	ObjPath = true,
	Pockets = true,      -- كشف دخول الجيب
	ShowPockets = true,  -- إظهار فم الجيب وأطراف الحافة (للمعايرة)
	PocketScale = 1.0,   -- حجم فم الجيب (1.0 = قياس رسمي)
	MiniMap = true,
	MapPos = 1,          -- 1 أعلى يمين ، 2 أعلى يسار ، 3 أسفل يمين ، 4 أسفل يسار
	MapSize = 2,         -- 1..4
	MapRot = 0,          -- تدوير الخريطة بمضاعفات 90°
	MapCustom = nil,     -- {x, y} بعد سحب الخريطة
	HUD = true,
	Cushion = 0.29,
	BallR = 0.18,
	Thick = 3,
}
local SOURCES = { "AUTO (شبكة+عصا)", "العصا فقط", "الكاميرا" }
local MAP_W = { 110, 150, 200, 260 }

-- أبعاد الطاولة الرسمية (WPA) بمقياس اللعبة: 1 بوصة = 0.16 ستد
local CORNER_MOUTH = 0.736   -- فم الجيب الزاوي ≈ 4.6 بوصة (بين طرفي الحافتين)
local SIDE_MOUTH = 0.816     -- فم الجيب الجانبي ≈ 5.1 بوصة
local NOSE_R = 0.04          -- استدارة طرف الحافة ≈ 0.25 بوصة
local EDGE_MARGIN = 0.04     -- أقل مسافة أمان للحكم "مؤكد"
local NET_AGREE = math.cos(math.rad(6)) -- أقصى فرق بين الشبكة والعصا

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

local pool = { lines = {}, circles = {}, strokes = {} }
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
	end
	return f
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
	end
	return f, pool.strokes[i]
end

local NEAR = 0.2

local function seg2d(pa, pb, color, thick, transp)
	local dx, dy = pb.X - pa.X, pb.Y - pa.Y
	local len = math.sqrt(dx * dx + dy * dy)
	if len < 1 then return end
	drawn.l = drawn.l + 1
	local f = getLine(drawn.l)
	f.BackgroundColor3 = color
	f.BackgroundTransparency = transp or 0
	f.Position = UDim2.fromOffset((pa.X + pb.X) / 2, (pa.Y + pb.Y) / 2)
	f.Size = UDim2.fromOffset(len, thick)
	f.Rotation = math.deg(atan2(dy, dx))
	f.Visible = true
end

local function circle2d(px, py, rad, color, th, trans)
	if rad < 2 then rad = 2 end
	drawn.c = drawn.c + 1
	local f, s = getCircle(drawn.c)
	f.Position = UDim2.fromOffset(px, py)
	f.Size = UDim2.fromOffset(rad * 2, rad * 2)
	s.Color = color
	s.Thickness = th or 2
	s.Transparency = trans or 0
	f.Visible = true
end

-- أوامر الخطوط (تُرسم على مرحلتين: إطار أسود ثم الخط الملون)
local cmd = { n = 0 }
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
	cmd.n = cmd.n + 1
	cmd[cmd.n] = { Vector2.new(pa.X, pa.Y), Vector2.new(pb.X, pb.Y), color, thick, transp, casing }
end

local function flushLines()
	for i = 1, cmd.n do
		local c = cmd[i]
		if c[6] then seg2d(c[1], c[2], c[6], c[4] + 3, 0.45) end
	end
	for i = 1, cmd.n do
		local c = cmd[i]
		seg2d(c[1], c[2], c[3], c[4], c[5])
		cmd[i] = nil
	end
	cmd.n = 0
end

local function drawCircle(c, r, color, th, trans)
	local cf = Camera.CFrame
	if -(cf:PointToObjectSpace(c)).Z < NEAR then return end
	local p = Camera:WorldToViewportPoint(c)
	local q = Camera:WorldToViewportPoint(c + cf.RightVector * r)
	local rad = math.sqrt((q.X - p.X) ^ 2 + (q.Y - p.Y) ^ 2)
	circle2d(p.X, p.Y, rad, color, th, trans)
end

local function endFrame()
	for i = drawn.l + 1, #pool.lines do
		if pool.lines[i].Visible then pool.lines[i].Visible = false end
	end
	for i = drawn.c + 1, #pool.circles do
		if pool.circles[i].Visible then pool.circles[i].Visible = false end
	end
end

-- اختبار عرض الواجهة
local testUntil = 0
local function drawTest()
	if os.clock() >= testUntil then return end
	local vp = Camera.ViewportSize
	local cx, cy = vp.X / 2, vp.Y / 2
	local red, grn = Color3.fromRGB(255, 60, 60), Color3.fromRGB(60, 255, 120)
	seg2d(Vector2.new(cx - 90, cy - 90), Vector2.new(cx + 90, cy + 90), red, 4, 0)
	seg2d(Vector2.new(cx - 90, cy + 90), Vector2.new(cx + 90, cy - 90), red, 4, 0)
	seg2d(Vector2.new(cx - 110, cy - 110), Vector2.new(cx + 110, cy - 110), grn, 3, 0)
	seg2d(Vector2.new(cx + 110, cy - 110), Vector2.new(cx + 110, cy + 110), grn, 3, 0)
	seg2d(Vector2.new(cx + 110, cy + 110), Vector2.new(cx - 110, cy + 110), grn, 3, 0)
	seg2d(Vector2.new(cx - 110, cy + 110), Vector2.new(cx - 110, cy - 110), grn, 3, 0)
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
local mmPool = { l = {}, d = {}, s = {} }
local mmN = { l = 0, d = 0 }

local function mmLine(ax, ay, bx, by, col, th, tr)
	local dx, dy = bx - ax, by - ay
	local len = math.sqrt(dx * dx + dy * dy)
	if len < 0.5 then return end
	mmN.l = mmN.l + 1
	local f = mmPool.l[mmN.l]
	if not f then
		f = Instance.new("Frame")
		f.BorderSizePixel = 0
		f.AnchorPoint = Vector2.new(0.5, 0.5)
		f.ZIndex = 12
		f.Visible = false
		f.Parent = mm
		mmPool.l[mmN.l] = f
	end
	f.BackgroundColor3 = col
	f.BackgroundTransparency = tr or 0
	f.Position = UDim2.fromOffset((ax + bx) / 2, (ay + by) / 2)
	f.Size = UDim2.fromOffset(len, th)
	f.Rotation = math.deg(atan2(dy, dx))
	f.Visible = true
end

local function mmDot(x, y, rad, fill, sc, sth, ft)
	mmN.d = mmN.d + 1
	local f = mmPool.d[mmN.d]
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
		mmPool.d[mmN.d] = f
		mmPool.s[mmN.d] = s
	end
	local s = mmPool.s[mmN.d]
	f.Position = UDim2.fromOffset(x, y)
	f.Size = UDim2.fromOffset(rad * 2, rad * 2)
	f.BackgroundColor3 = fill or Color3.new(0, 0, 0)
	f.BackgroundTransparency = fill and (ft or 0) or 1
	if sc then
		s.Enabled = true
		s.Color = sc
		s.Thickness = sth or 1
	else
		s.Enabled = false
	end
	f.Visible = true
end

local function mmFinish()
	for i = mmN.l + 1, #mmPool.l do
		if mmPool.l[i].Visible then mmPool.l[i].Visible = false end
	end
	for i = mmN.d + 1, #mmPool.d do
		if mmPool.d[i].Visible then mmPool.d[i].Visible = false end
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

-- المحور الأطول للعصا بتحليل PCA على زوايا الأجزاء المرئية
-- يرجع: اتجاه أفقي (غير مقلوب) ، المركز ، نسبة الاستطالة
local function stickAxis(inst)
	local parts = {}
	if inst:IsA("BasePart") then
		parts[1] = inst
	else
		for _, p in ipairs(inst:GetDescendants()) do
			if p:IsA("BasePart") and p.Transparency < 0.95 then
				parts[#parts + 1] = p
				if #parts >= 40 then break end
			end
		end
	end
	if #parts == 0 then return nil end
	local pts, n = {}, 0
	local cx, cy, cz = 0, 0, 0
	for _, p in ipairs(parts) do
		local cf, s = p.CFrame, p.Size * 0.5
		for sx = -1, 1, 2 do
			for sy = -1, 1, 2 do
				for sz = -1, 1, 2 do
					local w = cf * Vector3.new(sx * s.X, sy * s.Y, sz * s.Z)
					n = n + 1
					pts[n] = w
					cx, cy, cz = cx + w.X, cy + w.Y, cz + w.Z
				end
			end
		end
	end
	cx, cy, cz = cx / n, cy / n, cz / n
	local xx, xy, xz, yy, yz, zz = 0, 0, 0, 0, 0, 0
	for i = 1, n do
		local w = pts[i]
		local a, b, c = w.X - cx, w.Y - cy, w.Z - cz
		xx, xy, xz = xx + a * a, xy + a * b, xz + a * c
		yy, yz, zz = yy + b * b, yz + b * c, zz + c * c
	end
	local vx, vy, vz = 0.8, 0.45, 0.3
	local l1 = 0
	for _ = 1, 12 do
		local wx = xx * vx + xy * vy + xz * vz
		local wy = xy * vx + yy * vy + yz * vz
		local wz = xz * vx + yz * vy + zz * vz
		local m = math.sqrt(wx * wx + wy * wy + wz * wz)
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

local stickCands, stickScanT = {}, -10
local function scanSticks(cvf)
	local found = {}
	local function consider(root, limit)
		if not root then return end
		local okd, list = pcall(root.GetDescendants, root)
		if not okd then return end
		for i = 1, math.min(#list, limit) do
			local d = list[i]
			if (d:IsA("Model") or d:IsA("BasePart")) and isStickName(d.Name) then
				found[#found + 1] = d
			end
		end
	end
	consider(cvf, 2500)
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
end

local lastStick = { dir = nil, t = -10 }

local function nearestCue(cues, refPos)
	local best, bestD
	for _, c in ipairs(cues) do
		local d = (c[1].Position - refPos).Magnitude
		if not bestD or d < bestD then best, bestD = c, d end
	end
	return best, bestD
end

local function pickContext()
	local cvf = workspace:FindFirstChild("ClientVisuals")
	local balls = cvf and cvf:FindFirstChild("Balls")
	if not balls then return nil, "لا يوجد ClientVisuals.Balls (ادخل مباراة)" end

	local cues = {}
	for _, f in ipairs(balls:GetChildren()) do
		local c = f:FindFirstChild("CueBall")
		if c and c:IsA("BasePart") then cues[#cues + 1] = { c, f } end
	end
	if #cues == 0 then return nil, "لا توجد كرة بيضاء" end

	-- العصا: ابحث عن المرشحين وخذ الأقرب لكرة بيضاء
	local stick, sdir, bestCue, bestD
	if CFG.Source <= 2 then
		if os.clock() - stickScanT > 0.6 then
			stickScanT = os.clock()
			pcall(scanSticks, cvf)
		end
		for _, inst in ipairs(stickCands) do
			local rough
			if inst.Parent then
				if inst:IsA("BasePart") then
					rough = inst.Position
				else
					local okp, pv = pcall(inst.GetPivot, inst)
					if okp then rough = pv.Position end
				end
			end
			local near = false
			if rough then
				local _, dr = nearestCue(cues, rough)
				near = dr ~= nil and dr <= STICK_MAX_DIST + 30
			end
			if near then
				local h, cen = stickAxis(inst)
				if h then
					-- العصا الحقيقية محورها يمرّ بمركز البيضاء: نقيس البعد العمودي
					for _, c in ipairs(cues) do
						local v = Vector3.new(c[1].Position.X - cen.X, 0, c[1].Position.Z - cen.Z)
						local along = v:Dot(h)
						local perp = (v - h * along).Magnitude
						if perp <= STICK_PERP_MAX and math.abs(along) <= STICK_MAX_DIST then
							local score = perp
							if inst.Name:lower() == "cuestick" then score = score - 0.5 end
							if not bestD or score < bestD then
								bestD, bestCue, stick = score, c, inst
								sdir = (along < 0) and -h or h
							end
						end
					end
				end
			end
		end
		if sdir then
			lastStick.bc = bestCue
		elseif #stickCands > 0 then
			-- توجد عصي لكن لا واحدة مصطفة مع البيضاء (ليس دورك / العصا مخفية)
			local lb = lastStick.bc
			if lb and lb[1].Parent and lastStick.dir and os.clock() - lastStick.t < 0.6 then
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
	local tbls = workspace:FindFirstChild("Tables")
	local tbl = tbls and num and tbls:FindFirstChild("Table_" .. num)
	local cloth = tbl and tbl:FindFirstChild("Cloth")
	if not (cloth and cloth:IsA("BasePart")) then
		return nil, "لا توجد Table_" .. tostring(num) .. "/Cloth"
	end
	return {
		folder = folder, cue = cue, num = num, tbl = tbl, cloth = cloth,
		stick = stick, sdir = sdir, fallback = (CFG.Source <= 2 and not usedStick),
	}
end

--=========================================================
-- زاوية التصويب الحقيقية من اللعبة (AimBroadcast)
-- الحمولة: { tableId, userId, angle(rad), cueX_in, cueY_in, ... }
-- الإحداثيات بالبوصة (0.16 ستد/بوصة) والتحويل لإحداثيات الطاولة:
--   local = ( -x , +y ) ، واتجاه = ( -cos(angle) , +sin(angle) )
-- (تم التحقق منها من تقريرك؛ ويتحقق السكربت وقت التشغيل من موافقتها للعصا)
--=========================================================
local netAim = {}   -- [tableId] = { ang, uid, t }
local netTrust = {} -- [tableId] = true بعد التأكد من موافقة العصا

do
	local NET = RS:FindFirstChild("Net")
	local rm = NET and NET:FindFirstChild("AimBroadcast")
	if rm and (rm:IsA("RemoteEvent") or rm:IsA("UnreliableRemoteEvent")) then
		track(rm.OnClientEvent:Connect(function(...)
			local a = table.pack(...)
			local t = (type(a[1]) == "table") and a[1] or a
			local tid, uid, ang = tonumber(t[1]), tonumber(t[2]), tonumber(t[3])
			if tid and ang then
				netAim[tid] = { ang = ang, uid = uid, t = os.clock() }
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

local function aimDirection(ctx)
	if CFG.Source <= 2 then
		if CFG.Source == 1 then
			local nd, tid = netDirection(ctx)
			if nd then
				if ctx.sdir then
					if nd:Dot(ctx.sdir) >= NET_AGREE then
						netTrust[tid] = true
						lastStick.dir, lastStick.t = nd, os.clock()
						return nd, "net"
					end
				elseif netTrust[tid] then
					lastStick.dir, lastStick.t = nd, os.clock()
					return nd, "net*"
				end
			end
		end
		if ctx.sdir then
			lastStick.dir, lastStick.t = ctx.sdir, os.clock()
			return ctx.sdir, "stick"
		end
		if lastStick.dir and os.clock() - lastStick.t < 0.6 then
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
-- الجيوب بنموذج الحافتين (Jaws)
--  لكل جيب نقطتا طرف حافة (a, b) ؛ فم الجيب هو القطعة بينهما.
--  الكرة تدخل فقط إذا عبر مركزها القطعة a-b وبقي على بعد ≥ (نصف قطر
--  الكرة + استدارة الطرف) من كل طرف ؛ وإلا تضرب الحافة.
--=========================================================
local function buildPockets(FX, FZ, tc, hs, longX)
	local list = {}
	for _, sx in ipairs({ -1, 1 }) do
		for _, sz in ipairs({ -1, 1 }) do
			local a = Vector2.new(sx * (FX - tc), sz * FZ)
			local b = Vector2.new(sx * FX, sz * (FZ - tc))
			list[#list + 1] = { a = a, b = b, c = (a + b) / 2, R = (b - a).Magnitude / 2, side = false }
		end
	end
	for _, sg in ipairs({ -1, 1 }) do
		local a, b
		if longX then
			a, b = Vector2.new(-hs, sg * FZ), Vector2.new(hs, sg * FZ)
		else
			a, b = Vector2.new(sg * FX, -hs), Vector2.new(sg * FX, hs)
		end
		list[#list + 1] = { a = a, b = b, c = (a + b) / 2, R = hs, side = true }
	end
	return list
end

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

--=========================================================
-- المحاكاة: جدران (بامتداد حقيقي) / كرات / حافات / فتحات
--=========================================================
local function predict(ctx, dir3)
	local cloth = ctx.cloth
	local origin, ux, uz = frameOf(cloth)
	if not origin then return nil end
	local r = CFG.BallR
	local FX = cloth.Size.X / 2 - CFG.Cushion  -- وجه الحافة (كرة = لامس)
	local FZ = cloth.Size.Z / 2 - CFG.Cushion
	local Hx, Hz = FX - r, FZ - r              -- حد مركز الكرة
	if Hx < 1 or Hz < 1 then return nil end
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
	local diag = 2 * math.sqrt(Hx * Hx + Hz * Hz)

	local obs = {}
	for _, b in ipairs(ctx.folder:GetChildren()) do
		if b ~= ctx.cue and b:IsA("BasePart") and b.Transparency < 0.95 then
			local q = to2(b.Position)
			if math.abs(q.X) <= cloth.Size.X / 2 + 0.5 and math.abs(q.Y) <= cloth.Size.Z / 2 + 0.5
				and math.abs(b.Position.Y - y) < 0.6 then
				obs[#obs + 1] = { pos = q, part = b }
			end
		end
	end

	local RN = r + NOSE_R
	local longX = FX >= FZ
	local tc = CORNER_MOUTH * CFG.PocketScale / math.sqrt(2)
	local hs = SIDE_MOUTH * CFG.PocketScale / 2
	local pockets = CFG.Pockets and buildPockets(FX, FZ, tc, hs, longX) or {}
	local usePk = #pockets > 0

	-- امتداد الحافة المستقيمة (خارجه يوجد فم جيب)
	local function xWallOk(z)
		if not usePk then return true end
		local az = math.abs(z)
		if az > FZ - tc then return false end
		if (not longX) and az < hs then return false end
		return true
	end
	local function zWallOk(x)
		if not usePk then return true end
		local ax = math.abs(x)
		if ax > FX - tc then return false end
		if longX and ax < hs then return false end
		return true
	end

	local function trace(p, d, obstacles, maxBounces, maxLen)
		local segs, hit = {}, nil
		local remaining = maxLen
		local pos, dir = p, d
		for i = 0, maxBounces do
			local bt, ev = math.huge, nil

			-- جدران
			if dir.X > 1e-7 or dir.X < -1e-7 then
				local wx = (dir.X > 0) and Hx or -Hx
				local t = (wx - pos.X) / dir.X
				if t < 0 then t = 0 end
				if t < bt and xWallOk(pos.Y + dir.Y * t) then bt, ev = t, { k = "wall", axis = "x" } end
			end
			if dir.Y > 1e-7 or dir.Y < -1e-7 then
				local wz = (dir.Y > 0) and Hz or -Hz
				local t = (wz - pos.Y) / dir.Y
				if t < 0 then t = 0 end
				if t < bt and zWallOk(pos.X + dir.X * t) then bt, ev = t, { k = "wall", axis = "z" } end
			end

			-- كرات
			for k = 1, #obstacles do
				local q = obstacles[k]
				local f = pos - q.pos
				local bb = f:Dot(dir)
				local c = f:Dot(f) - (2 * r) * (2 * r)
				local disc = bb * bb - c
				if disc >= 0 then
					local t = -bb - math.sqrt(disc)
					if t > 1e-4 and t < bt then bt, ev = t, { k = "ball", q = q } end
				end
			end

			-- أطراف الحافات + فم الجيب
			for k = 1, #pockets do
				local pk = pockets[k]
				for n = 1, 2 do
					local N = (n == 1) and pk.a or pk.b
					local f = pos - N
					local bb = f:Dot(dir)
					local c = f:Dot(f) - RN * RN
					if c > 0 and bb < 0 then
						local disc = bb * bb - c
						if disc >= 0 then
							local t = -bb - math.sqrt(disc)
							if t >= 0 and t < bt then bt, ev = t, { k = "jaw", pk = pk, nose = N } end
						end
					end
				end
				local e = pk.b - pk.a
				local denom = dir.X * e.Y - dir.Y * e.X
				if math.abs(denom) > 1e-9 then
					local w = pk.a - pos
					local t = (w.X * e.Y - w.Y * e.X) / denom
					local u = (w.X * dir.Y - w.Y * dir.X) / denom
					if t >= 0 and u >= 0 and u <= 1 and t < bt then bt, ev = t, { k = "pocket", pk = pk } end
				end
			end

			local kind, t
			if (not ev) or bt > remaining then
				kind, t = "end", remaining
			else
				kind, t = ev.k, bt
			end

			local b = pos + dir * t
			segs[#segs + 1] = { a = pos, b = b, i = i, kind = kind }
			remaining = remaining - t

			if kind == "ball" then
				hit = { ghost = b, ball = ev.q, dirIn = dir }
				break
			elseif kind == "pocket" then
				local pk = ev.pk
				local clear = math.huge
				for _, N in ipairs({ pk.a, pk.b }) do
					local dperp = math.abs(dir.X * (N.Y - pos.Y) - dir.Y * (N.X - pos.X))
					if dperp < clear then clear = dperp end
				end
				clear = clear - RN
				hit = { pocket = pk.c, pk = pk, clear = clear, sure = clear >= EDGE_MARGIN }
				break
			elseif kind == "jaw" then
				hit = { jaw = true, pk = ev.pk, nose = ev.nose }
				break
			elseif kind == "end" then
				break
			else
				if ev.axis == "x" then
					dir = Vector2.new(-dir.X, dir.Y)
				else
					dir = Vector2.new(dir.X, -dir.Y)
				end
				pos = b
			end
		end
		return segs, hit
	end

	local segs, hit = trace(p0, d2, obs, CFG.Bounces, diag * (CFG.Bounces + 1) * 1.1)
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
			hit.objSegs, hit.objHit = trace(q, n, others, CFG.ObjBounces, diag * 1.1)
			local din = hit.dirIn
			local tang = din - n * din:Dot(n)
			if tang.Magnitude > 0.08 then
				hit.cueSegs, hit.cueHit = trace(hit.ghost, tang.Unit, others, 1, diag * 0.5)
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
-- الرسم ثلاثي الأبعاد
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

local function pushPath(to3, segs, col, thick, transp, stripe)
	local lc, cs = lineCol(col)
	for _, s in ipairs(segs) do
		local a, b = to3(s.a), to3(s.b)
		pushLine(a, b, lc, thick, transp, cs)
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

	-- مسار البيضاء (أبيض ، يخفت مع كل ارتداد)
	for _, s in ipairs(pred.segs) do
		local a, b = to3(s.a), to3(s.b)
		pushLine(a, b, WHITE, CFG.Thick, math.min(0.5, 0.03 + 0.12 * s.i), BLACK)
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
				pushLine(to3(s.a), to3(s.b), WHITE, math.max(2, CFG.Thick - 1), 0.3, BLACK)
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

local function renderMap(ctx, pred)
	if not CFG.MiniMap then
		if mm.Visible then mm.Visible = false end
		return
	end
	local map, W, H, scale = mapSetup(ctx.cloth)
	mm.Visible = true
	mm.Size = UDim2.fromOffset(W, H)
	mm.Position = mapPosition(W, H)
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
		mmLine(ax, ay, bx, by, WHITE, 2, math.min(0.5, 0.05 + 0.12 * s.i))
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
				mmLine(ax, ay, bx, by, WHITE, 1.5, 0.35)
			end
		end
		if h.objSegs then
			for _, s in ipairs(h.objSegs) do
				local ax, ay = map(s.a)
				local bx, by = map(s.b)
				mmLine(ax, ay, bx, by, lc, 3, 0)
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
local function renderHUD(pred)
	if not CFG.HUD then
		if hud.Visible then hud.Visible = false end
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
	hud.Text = text
	hud.BackgroundColor3 = bg
	hud.Visible = true
end

local function hideOverlays()
	if hud.Visible then hud.Visible = false end
	if mm.Visible then mm.Visible = false end
	tag.Visible = false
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
		local m1 = math.sqrt(v1x * v1x + v1z * v1z)
		local m2 = math.sqrt(v2x * v2x + v2z * v2z)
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
	add("=== C8 AIMLINE DIAG v2.1 ===")
	local exec = "?"
	if typeof(identifyexecutor) == "function" then
		local ok, n = pcall(identifyexecutor)
		if ok then exec = tostring(n) end
	end
	add(string.format("PlaceId=%s | exec=%s | shots recorded=%d", tostring(game.PlaceId), exec, DIAG.shots))
	add(string.format("CFG: bounces=%d obj=%d source=%s cushion=%.2f ballR=%.2f pocketScale=%.2f",
		CFG.Bounces, CFG.ObjBounces, SOURCES[CFG.Source], CFG.Cushion, CFG.BallR, CFG.PocketScale))
	add(string.format("pocket model: cornerMouth=%.3f sideMouth=%.3f noseR=%.3f edgeMargin=%.3f",
		CORNER_MOUTH, SIDE_MOUTH, NOSE_R, EDGE_MARGIN))
	local nt = {}
	for tid, ok in pairs(netTrust) do nt[#nt + 1] = tostring(tid) .. "=" .. tostring(ok) end
	add("net aim validated vs stick: " .. (#nt > 0 and table.concat(nt, ",") or "NO"))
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
addRow(function() return "ارتدادات البيضاء: " .. CFG.Bounces end, function() CFG.Bounces = CFG.Bounces % 6 + 1 end)
addRow(function() return "ارتدادات الكرة المصدومة: " .. CFG.ObjBounces end, function() CFG.ObjBounces = (CFG.ObjBounces + 1) % 4 end)
addRow(function() return "مصدر الاتجاه: " .. SOURCES[CFG.Source] end, function() CFG.Source = CFG.Source % #SOURCES + 1 end)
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

local function setStatus(txt, dt, short)
	statusT = statusT + dt
	if statusT >= 0.25 then
		statusT = 0
		statusLbl.Text = txt
		miniLbl.Text = " " .. (short or txt):sub(1, 40)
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
	setStatus(string.format("طاولة %s | %s | فتحات: نموذج رسمي | مقاطع %d", tostring(ctx.num), src,
		#pred.segs), dt, "✔ " .. src)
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
			tag.Position = UDim2.fromOffset(p.X, p.Y - 26)
			tag.Text = tagText or ""
			tag.TextColor3 = tagCol or WHITE
			tag.Visible = true
		else
			tag.Visible = false
		end
	else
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

print("🎱 Crazy8 AimLine V2.1 جاهز — اضغط زر 🎱 لفتح القائمة")
