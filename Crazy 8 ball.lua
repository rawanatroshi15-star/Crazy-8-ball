--[[=========================================================
  🎱 Crazy 8 Ball — Aim Line + Bounce Prediction  (V1.1)
  - Overlay محلي فقط (لا يُرسل شيئاً للسيرفر)
  - خط التصويب من الكرة البيضاء + ارتداده (حتى 6 ارتدادات)
  - كرة شبحية + مسار الكرة المصدومة + انحراف البيضاء + الفتحات (تقدير)
  V1.1:
   * إذا كانت العصا غير موجودة/بعيدة => يستخدم اتجاه الكاميرا تلقائياً
     (قبل ذلك كان يتوقف بصمت ولا يرسم شيئاً)
   * حالة صغيرة تحت زر 🎱 تظهر دائماً (تعرف السبب بدون فتح القائمة)
   * "اختبار الرسم": يرسم علامة X وإطاراً وسط الشاشة 3 ثوانٍ
     (إذا ما ظهرت => المشكلة في عرض الواجهة وليست في الطاولة)
   * DIAG لا يركّب hook افتراضياً (hookmetamethod أغلق Roblox على Delta)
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

local BIND = "C8AimLine_V1"
local Running = true
local conns = {}
local function track(c) conns[#conns + 1] = c return c end
local atan2 = math.atan2 or function(y, x) return math.atan(y, x) end

-- ⛔ تركيب hook على __namecall أغلق Roblox بالكامل على Delta (جوال).
-- لا تغيّره إلى true إلا إذا كنت متأكداً أن الـ executor يدعمه.
local ALLOW_HOOK = false

--=========================================================
-- CONFIG
--=========================================================
local CFG = {
	Enabled = true,
	Bounces = 3,        -- عدد الارتدادات المرسومة (1..6)
	Source = 1,         -- 1 = عصا اللعبة (مع رجوع للكاميرا) ، 2 = الكاميرا
	Ghost = true,       -- كرة شبحية عند الملامسة
	ObjPath = true,     -- مسار الكرة المصدومة + انحراف البيضاء
	Pockets = true,     -- إيقاف الخط عند الفتحات (تقدير)
	Cushion = 0.29,     -- سمك الحافة المطروح من نصف القماش
	BallR = 0.18,       -- نصف قطر الكرة
	MaxLen = 90,        -- أقصى طول للخط الرئيسي (studs)
	Thick = 3,          -- سماكة الخط بالبكسل
}
local SOURCES = { "CUE STICK", "CAMERA" }
local OBJ_LEN, CUE_LEN = 14, 5
local CORNER_R, SIDE_R = 0.85, 0.6
local STICK_MAX_DIST, CAMERA_MAX_DIST = 22, 70

--=========================================================
-- GUI
--=========================================================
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

local pool = { lines = {}, circles = {} }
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
	end
	return f
end

local NEAR = 0.2

-- خط بإحداثيات الشاشة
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

-- دائرة بإحداثيات الشاشة
local function circle2d(px, py, rad, color)
	if rad < 2 then rad = 2 end
	drawn.c = drawn.c + 1
	local f = getCircle(drawn.c)
	f.Position = UDim2.fromOffset(px, py)
	f.Size = UDim2.fromOffset(rad * 2, rad * 2)
	local s = f:FindFirstChildOfClass("UIStroke")
	if s then s.Color = color end
	f.Visible = true
end

-- خط في العالم
local function drawLine(a, b, color, thick, transp)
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
	seg2d(Vector2.new(pa.X, pa.Y), Vector2.new(pb.X, pb.Y), color, thick, transp)
end

-- دائرة في العالم
local function drawCircle(c, r, color)
	local cf = Camera.CFrame
	if -(cf:PointToObjectSpace(c)).Z < NEAR then return end
	local p = Camera:WorldToViewportPoint(c)
	local q = Camera:WorldToViewportPoint(c + cf.RightVector * r)
	local rad = math.sqrt((q.X - p.X) ^ 2 + (q.Y - p.Y) ^ 2)
	circle2d(p.X, p.Y, rad, color)
end

local function endFrame()
	for i = drawn.l + 1, #pool.lines do
		if pool.lines[i].Visible then pool.lines[i].Visible = false end
	end
	for i = drawn.c + 1, #pool.circles do
		if pool.circles[i].Visible then pool.circles[i].Visible = false end
	end
end

-- اختبار عرض الواجهة (لا يحتاج الطاولة)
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
	circle2d(cx, cy, 60, Color3.new(1, 1, 1))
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
-- الهندسة: إطار الطاولة + المحاكاة (جدران / كرات / فتحات)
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

-- اتجاه العصا: المحور الأطول للموديل (مسقط على سطح الطاولة) ويتجه نحو الكرة البيضاء
local function stickDir(stick, cuePos)
	local ok, cf, size = pcall(stick.GetBoundingBox, stick)
	if not ok or not cf then return nil end
	local axes = {
		{ cf.RightVector, size.X },
		{ cf.UpVector, size.Y },
		{ cf.LookVector, size.Z },
	}
	table.sort(axes, function(a, b) return a[2] > b[2] end)
	local v = axes[1][1]
	v = Vector3.new(v.X, 0, v.Z)
	if v.Magnitude < 0.05 then return nil end
	v = v.Unit
	local toBall = Vector3.new(cuePos.X - cf.Position.X, 0, cuePos.Z - cf.Position.Z)
	if toBall:Dot(v) < 0 then v = -v end
	return v
end

local function nearestCue(balls, refPos)
	local best, bestD, bestFolder
	for _, f in ipairs(balls:GetChildren()) do
		local cue = f:FindFirstChild("CueBall")
		if cue and cue:IsA("BasePart") then
			local d = (cue.Position - refPos).Magnitude
			if not bestD or d < bestD then best, bestD, bestFolder = cue, d, f end
		end
	end
	return best, bestD, bestFolder
end

local function pickContext()
	local cvf = workspace:FindFirstChild("ClientVisuals")
	local balls = cvf and cvf:FindFirstChild("Balls")
	if not balls then return nil, "لا يوجد ClientVisuals.Balls (ادخل مباراة)" end

	-- العصا (اختياري): إذا غابت أو بعدت نرجع للكاميرا
	local stickModel = cvf:FindFirstChild("CueStick")
	local stickCF
	if CFG.Source == 1 and stickModel and stickModel:IsA("Model") then
		local okp, cf = pcall(stickModel.GetPivot, stickModel)
		if okp then stickCF = cf end
	end

	local usedStick, fallback = false, false
	local best, bestD, bestFolder

	if stickCF then
		best, bestD, bestFolder = nearestCue(balls, stickCF.Position)
		if best and bestD <= STICK_MAX_DIST then
			usedStick = true
		else
			fallback = true
		end
	elseif CFG.Source == 1 then
		fallback = true
	end

	if not usedStick then
		local ref = charPos() or Camera.CFrame.Position
		best, bestD, bestFolder = nearestCue(balls, ref)
		if best and bestD > CAMERA_MAX_DIST then
			-- جرّب القرب من الكاميرا نفسها
			local b2, d2, f2 = nearestCue(balls, Camera.CFrame.Position)
			if b2 and d2 < bestD then best, bestD, bestFolder = b2, d2, f2 end
		end
	end

	if not best then return nil, "لا توجد كرة بيضاء" end
	if bestD > CAMERA_MAX_DIST and not usedStick then
		return nil, "الطاولة بعيدة (" .. math.floor(bestD) .. ")"
	end

	local num = bestFolder.Name:match("Balls_(.+)")
	local tbls = workspace:FindFirstChild("Tables")
	local tbl = tbls and num and tbls:FindFirstChild("Table_" .. num)
	local cloth = tbl and tbl:FindFirstChild("Cloth")
	if not (cloth and cloth:IsA("BasePart")) then
		return nil, "لا توجد Table_" .. tostring(num) .. "/Cloth"
	end
	return {
		folder = bestFolder, cue = best, num = num, tbl = tbl, cloth = cloth,
		stick = usedStick and stickModel or nil, fallback = fallback,
	}
end

local function aimDirection(ctx)
	if ctx.stick then
		local d = stickDir(ctx.stick, ctx.cue.Position)
		if d then return d, "stick" end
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

local function predict(ctx, dir3)
	local cloth = ctx.cloth
	local origin, ux, uz = frameOf(cloth)
	if not origin then return nil end
	local r = CFG.BallR
	local Hx = cloth.Size.X / 2 - CFG.Cushion - r
	local Hz = cloth.Size.Z / 2 - CFG.Cushion - r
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

	-- الكرات الأخرى على نفس الطاولة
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

	-- الفتحات (تقدير): 4 زوايا + منتصفا الطولين
	local pockets = {}
	if CFG.Pockets then
		for _, sx in ipairs({ -1, 1 }) do
			for _, sz in ipairs({ -1, 1 }) do
				pockets[#pockets + 1] = { Vector2.new(sx * Hx, sz * Hz), CORNER_R }
			end
			pockets[#pockets + 1] = { Vector2.new(0, sx * Hz), SIDE_R }
		end
	end
	local function nearPocket(p)
		for _, pk in ipairs(pockets) do
			if (p - pk[1]).Magnitude < pk[2] then return true end
		end
		return false
	end

	local function trace(p, d, obstacles, maxBounces, maxLen)
		local segs, hit = {}, nil
		local remaining = maxLen
		local pos, dir = p, d
		for i = 0, maxBounces do
			-- زمن الوصول للجدار
			local tx, tz = math.huge, math.huge
			if dir.X > 1e-7 then tx = (Hx - pos.X) / dir.X elseif dir.X < -1e-7 then tx = (-Hx - pos.X) / dir.X end
			if dir.Y > 1e-7 then tz = (Hz - pos.Y) / dir.Y elseif dir.Y < -1e-7 then tz = (-Hz - pos.Y) / dir.Y end
			if tx < 0 then tx = 0 end
			if tz < 0 then tz = 0 end
			local tw = math.min(tx, tz)

			-- زمن ملامسة أول كرة
			local tb, qb = math.huge, nil
			for k = 1, #obstacles do
				local q = obstacles[k]
				local f = pos - q.pos
				local bb = f:Dot(dir)
				local c = f:Dot(f) - (2 * r) * (2 * r)
				local disc = bb * bb - c
				if disc >= 0 then
					local t = -bb - math.sqrt(disc)
					if t > 1e-4 and t < tb then tb, qb = t, q end
				end
			end

			local kind, t
			if qb and tb <= tw and tb <= remaining then
				kind, t = "ball", tb
			elseif tw <= remaining then
				kind, t = "wall", tw
			else
				kind, t = "end", remaining
			end

			local b = pos + dir * t
			segs[#segs + 1] = { a = pos, b = b, i = i }
			remaining = remaining - t

			if kind == "ball" then
				hit = { ghost = b, ball = qb, dirIn = dir }
				break
			elseif kind == "end" then
				break
			else
				if #pockets > 0 and nearPocket(b) then
					hit = { pocket = b }
					break
				end
				if tx < tz then
					dir = Vector2.new(-dir.X, dir.Y)
				elseif tz < tx then
					dir = Vector2.new(dir.X, -dir.Y)
				else
					dir = -dir
				end
				pos = b
			end
		end
		return segs, hit
	end

	local segs, hit = trace(p0, d2, obs, CFG.Bounces, CFG.MaxLen)
	local pred = { segs = segs, hit = hit, to2 = to2, to3 = to3, p0 = p0, d2 = d2 }

	if hit and hit.ball and CFG.ObjPath then
		local q = hit.ball.pos
		local n = q - hit.ghost
		if n.Magnitude > 1e-4 then
			n = n.Unit
			local others = {}
			for _, o in ipairs(obs) do
				if o ~= hit.ball then others[#others + 1] = o end
			end
			hit.objSegs, hit.objHit = trace(q, n, others, 1, OBJ_LEN)
			local din = hit.dirIn
			local tang = din - n * din:Dot(n)
			if tang.Magnitude > 0.08 then
				hit.cueSegs = trace(hit.ghost, tang.Unit, others, 1, CUE_LEN)
			end
		end
	end
	return pred
end

--=========================================================
-- الرسم
--=========================================================
local COL_MAIN = {
	Color3.fromRGB(255, 255, 255), Color3.fromRGB(80, 230, 255), Color3.fromRGB(255, 235, 90),
	Color3.fromRGB(255, 150, 60), Color3.fromRGB(255, 90, 200), Color3.fromRGB(120, 255, 120),
	Color3.fromRGB(200, 200, 255),
}
local COL_OBJ = Color3.fromRGB(255, 160, 40)
local COL_CUE = Color3.fromRGB(110, 190, 255)
local COL_POCKET = Color3.fromRGB(60, 255, 120)

local function render(pred)
	local to3 = pred.to3
	for _, s in ipairs(pred.segs) do
		local col = COL_MAIN[math.min(s.i + 1, #COL_MAIN)]
		drawLine(to3(s.a), to3(s.b), col, CFG.Thick, 0.05)
	end
	local h = pred.hit
	if not h then return end
	if h.pocket then
		drawCircle(to3(h.pocket), CFG.BallR * 1.8, COL_POCKET)
	end
	if h.ball then
		if CFG.Ghost then drawCircle(to3(h.ghost), CFG.BallR, Color3.new(1, 1, 1)) end
		if h.objSegs then
			for _, s in ipairs(h.objSegs) do
				drawLine(to3(s.a), to3(s.b), COL_OBJ, CFG.Thick, 0.1)
			end
			if h.objHit and h.objHit.pocket then
				drawCircle(to3(h.objHit.pocket), CFG.BallR * 1.8, COL_POCKET)
			end
		end
		if h.cueSegs then
			for _, s in ipairs(h.cueSegs) do
				drawLine(to3(s.a), to3(s.b), COL_CUE, math.max(2, CFG.Thick - 1), 0.15)
			end
		end
	end
end

--=========================================================
-- DIAG: تسجيل 25 ثانية (بدون hook افتراضياً)
--=========================================================
local DIAG = {
	on = false, t0 = 0, busy = false, shots = 0, moving = false, stillT = 0,
	remote = {}, hook = {}, trackTxt = {}, snap = nil, lastPredText = nil,
	lastCtx = nil, lastCtxT = 0, stickText = nil, lastP = nil, hooked = false,
}
local diagBtn -- يُنشأ مع الواجهة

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
		local r = NET and NET:FindFirstChild(name)
		if r and (r:IsA("RemoteEvent") or r:IsA("UnreliableRemoteEvent")) then
			track(r.OnClientEvent:Connect(function(...)
				if not DIAG.on then return end
				pcall(logRemote, DIAG.remote, name, table.pack(...))
			end))
		end
	end
end

local function installHook()
	if not ALLOW_HOOK or DIAG.hooked then return end
	if typeof(hookmetamethod) ~= "function" or typeof(getnamecallmethod) ~= "function"
		or typeof(checkcaller) ~= "function" then
		return
	end
	local TRACK = { AimUpdate = true, ShotFired = true, MatchAction = true, RequestRerack = true }
	local old
	local ok = pcall(function()
		old = hookmetamethod(game, "__namecall", function(self, ...)
			if DIAG.on and not DIAG.busy then
				local m = getnamecallmethod()
				if m == "FireServer" then
					DIAG.busy = true
					pcall(function()
						if checkcaller() then return end
						local nm = self.Name
						if TRACK[nm] then logRemote(DIAG.hook, nm, table.pack(...)) end
					end)
					DIAG.busy = false
				end
			end
			return old(self, ...)
		end)
	end)
	DIAG.hooked = ok
end

local function describePred(pred, how)
	local parts = { "src=" .. tostring(how), "p0=" .. fmt2(pred.p0), "dir=" .. fmt2(pred.d2) }
	for i, s in ipairs(pred.segs) do
		parts[#parts + 1] = string.format("seg%d %s->%s", i - 1, fmt2(s.a), fmt2(s.b))
	end
	local h = pred.hit
	if h then
		if h.ball then
			parts[#parts + 1] = "hit " .. h.ball.part.Name .. " ghost=" .. fmt2(h.ghost)
		elseif h.pocket then
			parts[#parts + 1] = "pocket@" .. fmt2(h.pocket)
		end
	end
	return table.concat(parts, " | ")
end

local function describeStick(stick, cuePos)
	local L = {}
	local okb, cf, size = pcall(stick.GetBoundingBox, stick)
	L[#L + 1] = "stick: " .. stick:GetFullName() .. " (" .. stick.ClassName .. ")"
	if okb then
		L[#L + 1] = "  bbox " .. sum(cf) .. " size " .. sum(size)
		L[#L + 1] = "  bbox center minus cue ball: " .. sum(cf.Position - cuePos)
	end
	local d = stickDir(stick, cuePos)
	L[#L + 1] = "  computed dir: " .. (d and sum(d) or "nil")
	local n = 0
	for _, p in ipairs(stick:GetDescendants()) do
		if p:IsA("BasePart") then
			n = n + 1
			if n > 40 then L[#L + 1] = "  ..." break end
			L[#L + 1] = string.format("  %s (%s) size=%s off=%s look=%s tr=%.2f", p.Name, p.ClassName,
				sum(p.Size), sum(p.Position - cuePos), sum(p.CFrame.LookVector), p.Transparency)
		end
	end
	return table.concat(L, "\n")
end

local function diagTick(ctx, pred, how, dt)
	DIAG.lastCtx, DIAG.lastCtxT = ctx, os.clock()
	if ctx.stick and not DIAG.stickText then
		local ok, txt = pcall(describeStick, ctx.stick, ctx.cue.Position)
		DIAG.stickText = ok and txt or ("describeStick error: " .. tostring(txt))
	end
	if pred then DIAG.lastPredText = describePred(pred, how) end
end

local function diagTrack(ctx, dt)
	local origin, ux, uz = frameOf(ctx.cloth)
	if not origin then return end
	local d = ctx.cue.Position - origin
	local p = Vector2.new(d:Dot(ux), d:Dot(uz))
	local last = DIAG.lastP
	if last then
		if (p - last).Magnitude > 0.01 then
			if not DIAG.moving then
				DIAG.moving = true
				DIAG.shots = DIAG.shots + 1
				DIAG.trackTxt[#DIAG.trackTxt + 1] = string.format("--- shot %d starts | aim before shot: %s",
					DIAG.shots, tostring(DIAG.lastPredText))
			end
			DIAG.stillT = 0
			if #DIAG.trackTxt < 1500 then
				DIAG.trackTxt[#DIAG.trackTxt + 1] = string.format("%.2f %.3f %.3f", os.clock() - DIAG.t0, p.X, p.Y)
			end
		else
			DIAG.stillT = DIAG.stillT + dt
			if DIAG.moving and DIAG.stillT > 0.6 then DIAG.moving = false end
		end
	end
	DIAG.lastP = p
end

local function finishDiag()
	DIAG.on = false
	local L = {}
	local function add(s) L[#L + 1] = s end
	add("=== C8 AIMLINE DIAG v1.1 ===")
	local exec = "?"
	if typeof(identifyexecutor) == "function" then
		local ok, n = pcall(identifyexecutor)
		if ok then exec = tostring(n) end
	end
	add(string.format("PlaceId=%s | exec=%s | shots recorded=%d", tostring(game.PlaceId), exec, DIAG.shots))
	add(string.format("CFG: bounces=%d source=%s cushion=%.2f ballR=%.2f maxLen=%d pockets=%s ghost=%s obj=%s",
		CFG.Bounces, SOURCES[CFG.Source], CFG.Cushion, CFG.BallR, CFG.MaxLen, tostring(CFG.Pockets),
		tostring(CFG.Ghost), tostring(CFG.ObjPath)))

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
					bl[#bl + 1] = string.format("%s(%.2f,%.2f)", b.Name, d:Dot(ux), d:Dot(uz))
				end
			end
			add("balls (table-local x,z): " .. table.concat(bl, " "))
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
		add("no table context was captured (put the cue stick near your table while recording)")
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
	add("--- FireServer (client -> server) ---")
	if not DIAG.hooked then add("(hook disabled)") end
	for name, l in pairs(DIAG.hook) do
		add(string.format("[%s] n=%d", name, l.n))
		for _, s in ipairs(l.first) do add("  first: " .. s) end
		for _, s in ipairs(l.last) do add("  last : " .. s) end
	end
	add("")
	add("--- cue ball real path (t x z, table-local) ---")
	local tt = DIAG.trackTxt
	local step = math.max(1, math.ceil(#tt / 320))
	for i = 1, #tt do
		local s = tt[i]
		if s:sub(1, 3) == "---" or (i % step == 0) then add(s) end
	end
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
	DIAG.remote, DIAG.hook, DIAG.trackTxt = {}, {}, {}
	DIAG.shots, DIAG.moving, DIAG.stillT, DIAG.lastP = 0, false, 0, nil
	DIAG.stickText, DIAG.snap = nil, nil
	installHook()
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
-- القائمة الصغيرة
--=========================================================
local ROW_BG = Color3.fromRGB(34, 34, 40)
local ACCENT = Color3.fromRGB(0, 180, 160)

local function corner(o, r)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r)
	c.Parent = o
end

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

-- حالة صغيرة تحت الزر (تظهر دائماً)
local miniLbl = Instance.new("TextLabel")
miniLbl.Size = UDim2.fromOffset(170, 14)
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

local panel = Instance.new("Frame")
panel.Size = UDim2.new(0, 250, 0, 0)
panel.AutomaticSize = Enum.AutomaticSize.Y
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
	pad.PaddingLeft, pad.PaddingRight = UDim.new(0, 6), UDim.new(0, 6)
	pad.Parent = panel
end

local statusLbl = Instance.new("TextLabel")
statusLbl.Size = UDim2.new(1, 0, 0, 30)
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

local function onoff(v) return v and "ON" or "OFF" end

addRow(function() return "الخط: " .. onoff(CFG.Enabled) end, function() CFG.Enabled = not CFG.Enabled end)
addRow(function() return "الارتدادات: " .. CFG.Bounces end, function() CFG.Bounces = CFG.Bounces % 6 + 1 end)
addRow(function() return "مصدر الاتجاه: " .. SOURCES[CFG.Source] end, function() CFG.Source = CFG.Source % #SOURCES + 1 end)
addRow(function() return "كرة شبحية (Ghost): " .. onoff(CFG.Ghost) end, function() CFG.Ghost = not CFG.Ghost end)
addRow(function() return "مسار الكرة المصدومة: " .. onoff(CFG.ObjPath) end, function() CFG.ObjPath = not CFG.ObjPath end)
addRow(function() return "الفتحات: " .. onoff(CFG.Pockets) end, function() CFG.Pockets = not CFG.Pockets end)

-- هامش الجدار (Cushion) مع - / +
do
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

	local function refresh() lbl.Text = string.format("هامش الجدار: %.2f", CFG.Cushion) end
	refresh()
	refreshers[#refreshers + 1] = refresh

	local function mk(text, x, delta)
		local b = Instance.new("TextButton")
		b.Size = UDim2.new(0, 32, 0, 22)
		b.Position = UDim2.new(1, x, 0.5, -11)
		b.BackgroundColor3 = Color3.fromRGB(60, 60, 70)
		b.TextColor3 = Color3.new(1, 1, 1)
		b.Font = Enum.Font.GothamBold
		b.TextSize = 14
		b.Text = text
		b.ZIndex = 22
		b.Parent = holder
		corner(b, 5)
		b.MouseButton1Click:Connect(function()
			CFG.Cushion = math.clamp(math.floor((CFG.Cushion + delta) * 100 + 0.5) / 100, 0, 1)
			refresh()
		end)
	end
	mk("-", -72, -0.02)
	mk("+", -36, 0.02)
end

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
		local bp = toggleBtn.AbsolutePosition
		local px = bp.X + 46
		if px + 256 > vp.X then px = bp.X - 256 end
		local py = math.clamp(bp.Y, 4, math.max(4, vp.Y - 360))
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
		miniLbl.Text = " " .. (short or txt):sub(1, 34)
	end
end

local function step(dt)
	if not CFG.Enabled then
		setStatus("الخط مُطفأ", dt)
		return
	end
	local ctx, why = pickContext()
	if not ctx then
		setStatus(tostring(why), dt, "✖ " .. tostring(why))
		-- أثناء تسجيل DIAG: نكمل تتبع الكرة حتى لو اختفت العصا بعد الرمية
		if DIAG.on and DIAG.lastCtx and DIAG.lastCtx.cue and DIAG.lastCtx.cue.Parent
			and (os.clock() - DIAG.lastCtxT) < 15 then
			diagTrack(DIAG.lastCtx, dt)
		end
		return
	end
	local dir3, how = aimDirection(ctx)
	if not dir3 then
		setStatus("لا يمكن تحديد الاتجاه", dt)
		return
	end
	local pred = predict(ctx, dir3)
	if not pred then
		setStatus("فشل حساب الطاولة", dt)
		return
	end
	render(pred)
	local src = how .. (ctx.fallback and " (بدل العصا)" or "")
	setStatus(string.format("طاولة %s | %s | ارتداد %d | مقاطع %d", tostring(ctx.num), src, CFG.Bounces, #pred.segs),
		dt, "✔ " .. src)
	if DIAG.on then
		diagTrack(ctx, dt)
		diagTick(ctx, pred, how, dt)
	end
end

RunService:BindToRenderStep(BIND, Enum.RenderPriority.Last.Value, function(dt)
	if not Running then return end
	Camera = workspace.CurrentCamera
	if not Camera then return end
	drawn.l, drawn.c = 0, 0
	pcall(drawTest)
	local ok, err = pcall(step, dt)
	if not ok and not errShown then
		errShown = true
		warn("[C8AimLine] خطأ: " .. tostring(err))
		statusLbl.Text = "خطأ: " .. tostring(err):sub(1, 90)
		miniLbl.Text = " خطأ: " .. tostring(err):sub(1, 28)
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

print("🎱 Crazy8 AimLine V1.1 جاهز — اضغط زر 🎱 لفتح القائمة")
