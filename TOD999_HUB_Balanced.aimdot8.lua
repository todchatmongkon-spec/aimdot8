--[[
    TOD999 HUB | BALANCED BUILD
    รวมทุกอย่างในไฟล์เดียว:
      - Head Lock + เป้าปืนปรับเองได้ + ปุ่มลอย + ตั้งเป้าด้วย 3s -> TAP
      - ESP: NORMAL (ชื่อ/ระยะ/ทีม) หรือ TOD999HUB (ลูกศรชี้ลงสีตามทีม)
      - Team Check + Team Filter (LOCK / SKIP)
      - Lock Style: NORMAL (จุดแดง/เขียว) หรือ TOD999HUB (ลูกศรชี้ลงสีตามทีม)
      - Anti-Lag / Anti-Freeze (ปรับอัตโนมัติตาม FPS)
      - รันซ้ำได้ (ตัวเก่าจะถูกปิดให้เอง) และปุ่ม X ปิดสคริปต์

    ปรับค่าเริ่มต้นได้ที่ Settings / AntiLag / Perf ด้านล่าง
]]

local env = (getgenv and getgenv()) or _G
if env.TOD999_HUB_UNLOAD then
    pcall(env.TOD999_HUB_UNLOAD)
end

local Players = game:GetService("Players")
local Teams = game:GetService("Teams")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Lighting = game:GetService("Lighting")
local CoreGui = game:GetService("CoreGui")
local LocalPlayer = Players.LocalPlayer
local Camera = workspace.CurrentCamera

-- =========================================================================
-- // ค่าตั้งต้น
-- =========================================================================
local Settings = {
    Enabled = false,
    TeamCheck = true,                       -- ไม่ล็อกผู้เล่นทีมเดียวกัน
    ESP = true,                             -- แสดงชื่อและทีม
    MaxDistance = 5000,
    HeadOffsetY = 0.4,
    CrosshairPos = Vector2.new(355, 180),   -- ตำแหน่งเป้าเริ่มต้น
    AllowedTeams = {},                      -- true = ล็อก, false = ข้าม
    LockStyle = "Normal",                   -- "Normal" หรือ "TOD999HUB" (ลูกศรชี้ลงสีตามทีม)
    EspStyle = "Normal",                    -- "Normal" หรือ "TOD999HUB" (ลูกศรชี้ลงสีตามทีม)
}

local AntiLag = {
    Enabled = true,
    Particles = true,        -- ปิด Particle / Trail / Smoke / Fire / Sparkles
    Effects = true,          -- ปิด Bloom / Blur / SunRays / DOF / ColorCorrection
    Shadows = true,          -- ปิดเงาทั้งฉาก
    SimplifyParts = false,   -- true = Material เรียบ + ไม่สะท้อน (แมพจะดูแบนลง)
    QualityLevel = Enum.QualityLevel.Level05, -- สมดุล: ลื่นขึ้นแต่ภาพยังดูได้
    FrameBudget = 0.002,     -- เวลาสูงสุดต่อเฟรมสำหรับประมวลผลคิว (วินาที)
    LowFps = 30,
    MidFps = 45,
}

local Perf = {
    EspInterval = 0.15,        -- ปรับอัตโนมัติตาม FPS
    TargetScanInterval = 0.08, -- ความถี่ค้นหาเป้าหมายใหม่ตอนยังไม่ล็อก
}

local EXPANDED_HEIGHT = 380

local LockedTarget = nil
local isPickingCrosshair = false
local EspObjects = {}
local TeamButtons = {}
local Unloaded = false

local Connections = {}
local function Track(conn)
    Connections[#Connections + 1] = conn
    return conn
end

Track(workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
    Camera = workspace.CurrentCamera
end))

-- =========================================================================
-- // ตัวช่วยสร้าง UI
-- =========================================================================
local function New(class, props, parent)
    local inst = Instance.new(class)
    for k, v in pairs(props) do
        inst[k] = v
    end
    if parent then
        inst.Parent = parent
    end
    return inst
end

local function Round(parent, radius)
    return New("UICorner", { CornerRadius = UDim.new(0, radius) }, parent)
end

local function ParentGui(gui)
    if gethui then
        local ok = pcall(function()
            gui.Parent = gethui()
        end)
        if ok and gui.Parent then
            return
        end
    end
    local ok = pcall(function()
        gui.Parent = CoreGui
    end)
    if not ok or not gui.Parent then
        gui.Parent = LocalPlayer:WaitForChild("PlayerGui")
    end
end

-- =========================================================================
-- // ทีม
-- =========================================================================
local function GetTeamInfo(player)
    if player.Team then
        local teamColor = player.Team.TeamColor and player.Team.TeamColor.Color or Color3.fromRGB(220, 220, 235)
        return player.Team.Name, teamColor
    elseif player.TeamColor and player.TeamColor.Name ~= "White" then
        return player.TeamColor.Name, player.TeamColor.Color
    end
    return "No Team", Color3.fromRGB(200, 200, 215)
end

local function IsTeammate(player)
    if not Settings.TeamCheck then
        return false
    end
    if not player or player == LocalPlayer then
        return true
    end
    if LocalPlayer.Team and player.Team then
        return LocalPlayer.Team == player.Team
    end
    if LocalPlayer.TeamColor and player.TeamColor then
        return LocalPlayer.TeamColor == player.TeamColor
    end
    return false
end

local function IsTeamAllowed(player)
    local teamName = GetTeamInfo(player)
    if Settings.AllowedTeams[teamName] == nil then
        Settings.AllowedTeams[teamName] = true
    end
    return Settings.AllowedTeams[teamName]
end

-- =========================================================================
-- // ESP (อัปเดตข้อความเฉพาะตอนที่เปลี่ยนจริง)
-- =========================================================================
local function RemoveESP(player)
    local espData = EspObjects[player]
    if espData then
        if espData.Gui then
            espData.Gui:Destroy()
        end
        EspObjects[player] = nil
    end
end

local function CreateOrUpdateESP(player)
    if player == LocalPlayer then return end
    if not Settings.ESP then
        RemoveESP(player)
        return
    end

    local char = player.Character
    local humanoid = char and char:FindFirstChildOfClass("Humanoid")
    local head = char and (char:FindFirstChild("Head") or char:FindFirstChild("HumanoidRootPart"))

    if not char or not humanoid or humanoid.Health <= 0 or not head then
        RemoveESP(player)
        return
    end

    local espData = EspObjects[player]
    if not espData or not espData.Gui or not espData.Gui.Parent then
        local billboard = New("BillboardGui", {
            Name = "TOD999_ESP_" .. player.Name,
            Adornee = head,
            Size = UDim2.new(0, 180, 0, 42),
            StudsOffset = Vector3.new(0, 2.2, 0),
            AlwaysOnTop = true,
        })

        local label = New("TextLabel", {
            Name = "InfoLabel",
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundTransparency = 1,
            Font = Enum.Font.GothamBold,
            TextSize = 12,
            TextStrokeTransparency = 0.25,
            TextStrokeColor3 = Color3.new(0, 0, 0),
            TextWrapped = true,
        }, billboard)

        local arrow = New("TextLabel", {
            Name = "ArrowMarker",
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundTransparency = 1,
            Font = Enum.Font.GothamBold,
            Text = "▼",
            TextSize = 30,
            TextStrokeTransparency = 0.2,
            TextStrokeColor3 = Color3.new(0, 0, 0),
            Visible = false,
        }, billboard)

        ParentGui(billboard)

        espData = {
            Gui = billboard, Label = label, Arrow = arrow,
            LastText = nil, LastColor = nil, LastStyle = nil, LastDim = nil,
        }
        EspObjects[player] = espData
    elseif espData.Gui.Adornee ~= head then
        espData.Gui.Adornee = head
    end

    local teamName, teamColor = GetTeamInfo(player)
    local isArrow = (Settings.EspStyle == "TOD999HUB")

    if espData.LastStyle ~= Settings.EspStyle then
        espData.LastStyle = Settings.EspStyle
        espData.LastText = nil
        espData.LastDim = nil
        espData.Label.TextTransparency = 0
        espData.Arrow.TextTransparency = 0
        espData.Label.Visible = true
        if isArrow then
            -- ป้ายชื่อ+ระยะอยู่บน ลูกศร ▼ ชี้ลงอยู่ใต้ป้าย
            espData.Gui.Size = UDim2.new(0, 170, 0, 54)
            espData.Gui.StudsOffset = Vector3.new(0, 2.4, 0)
            espData.Label.Position = UDim2.new(0, 0, 0, 0)
            espData.Label.Size = UDim2.new(1, 0, 0, 18)
            espData.Label.TextWrapped = false
            espData.Arrow.AnchorPoint = Vector2.new(0.5, 0)
            espData.Arrow.Position = UDim2.new(0.5, 0, 0, 20)
            espData.Arrow.Size = UDim2.fromOffset(40, 32)
            espData.Arrow.Visible = true
        else
            espData.Gui.Size = UDim2.new(0, 180, 0, 42)
            espData.Gui.StudsOffset = Vector3.new(0, 2.2, 0)
            espData.Label.Position = UDim2.new(0, 0, 0, 0)
            espData.Label.Size = UDim2.new(1, 0, 1, 0)
            espData.Label.TextWrapped = true
            espData.Arrow.Visible = false
        end
    end

    if espData.LastColor ~= teamColor then
        espData.LastColor = teamColor
        espData.Label.TextColor3 = teamColor
        espData.Arrow.TextColor3 = teamColor
    end

    local dist = math.floor((head.Position - Camera.CFrame.Position).Magnitude)
    local text
    if isArrow then
        -- เพื่อนทีม / ทีมที่ SKIP จะจางลง
        local dim = IsTeammate(player) or not IsTeamAllowed(player)
        if espData.LastDim ~= dim then
            espData.LastDim = dim
            local tr = dim and 0.55 or 0
            espData.Arrow.TextTransparency = tr
            espData.Label.TextTransparency = tr
        end
        text = string.format("%s [%dm]", player.DisplayName, dist)
    else
        local tagPrefix = IsTeammate(player) and "[ALLY] " or (not IsTeamAllowed(player) and "[SKIP] " or "")
        text = string.format("%s%s [%dm]\nTeam: %s", tagPrefix, player.DisplayName, dist, teamName)
    end

    if espData.LastText ~= text then
        espData.LastText = text
        espData.Label.Text = text
    end
end

local function RefreshAllESP()
    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= LocalPlayer then
            CreateOrUpdateESP(player)
        end
    end
end

-- =========================================================================
-- // GUI หลัก + เป้า
-- =========================================================================
local ScreenGui = New("ScreenGui", {
    Name = "TOD999_MainHubUI",
    ResetOnSpawn = false,
    IgnoreGuiInset = true,
})
ParentGui(ScreenGui)

local CrosshairDot = New("Frame", {
    Name = "HeadDot",
    AnchorPoint = Vector2.new(0.5, 0.5),
    BackgroundColor3 = Color3.fromRGB(255, 50, 50),
    BorderSizePixel = 0,
    Position = UDim2.fromOffset(Settings.CrosshairPos.X, Settings.CrosshairPos.Y),
    Size = UDim2.new(0, 8, 0, 8),
    Visible = false,
}, ScreenGui)
Round(CrosshairDot, 8)


-- // ลูกศรชี้ลงเหนือหัวเป้าหมาย สีตามทีม (สไตล์ TOD999HUB)
local MarkerGui = New("BillboardGui", {
    Name = "TOD999_LockMarker",
    Size = UDim2.fromOffset(130, 170),
    AlwaysOnTop = true,
    Enabled = false,
})

-- ลูกศร ▼ เหนือหัว (เด้งขึ้นลง)
local MarkerArrow = New("TextLabel", {
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.new(0.5, 0, 0.5, -62),
    Size = UDim2.fromOffset(34, 30),
    BackgroundTransparency = 1,
    Font = Enum.Font.GothamBlack,
    Text = "\226\150\188", -- ▼
    TextScaled = true,
    TextColor3 = Color3.new(1, 1, 1),
    TextStrokeTransparency = 0,
    TextStrokeColor3 = Color3.new(0, 0, 0),
}, MarkerGui)

-- กรอบเล็งสี่มุมรอบหัว (หดเข้าหาเป้าตอนล็อก แล้วเต้นเบาๆ)
local MarkerBox = New("Frame", {
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.new(0.5, 0, 0.5, 0),
    Size = UDim2.fromOffset(64, 64),
    BackgroundTransparency = 1,
}, MarkerGui)

local MarkerParts = {}
for _, corner in ipairs({ { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } }) do
    for _, dim in ipairs({ Vector2.new(16, 3), Vector2.new(3, 16) }) do
        local piece = New("Frame", {
            AnchorPoint = Vector2.new(corner[1], corner[2]),
            Position = UDim2.new(corner[1], 0, corner[2], 0),
            Size = UDim2.fromOffset(dim.X, dim.Y),
            BackgroundColor3 = Color3.new(1, 1, 1),
            BorderSizePixel = 0,
        }, MarkerBox)
        New("UIStroke", { Thickness = 1, Color = Color3.new(0, 0, 0) }, piece)
        MarkerParts[#MarkerParts + 1] = piece
    end
end

local MarkerLabel = New("TextLabel", {
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.new(0.5, 0, 0.5, 52),
    Size = UDim2.fromOffset(130, 18),
    BackgroundTransparency = 1,
    Font = Enum.Font.GothamBold,
    TextSize = 11,
    TextColor3 = Color3.new(1, 1, 1),
    TextStrokeTransparency = 0.2,
    TextStrokeColor3 = Color3.new(0, 0, 0),
}, MarkerGui)
ParentGui(MarkerGui)

local markerTarget = nil
local markerPlayer = nil
local markerColor = nil
local markerSince = 0
local markerDist = -1
local markerColorAt = 0

local function HideMarker()
    if MarkerGui.Enabled then
        MarkerGui.Enabled = false
    end
    markerTarget = nil
    markerPlayer = nil
end

local function ShowMarker(head)
    local now = os.clock()

    if markerTarget ~= head then
        markerTarget = head
        markerSince = now
        markerDist = -1
        markerColorAt = 0
        markerPlayer = head.Parent and Players:GetPlayerFromCharacter(head.Parent) or nil
        MarkerGui.Adornee = head
    end

    -- สีตามทีม (เช็กซ้ำทุก 0.5 วิ เผื่อเปลี่ยนทีมกลางทาง)
    if now >= markerColorAt then
        markerColorAt = now + 0.5
        local color = Color3.new(1, 1, 1)
        if markerPlayer then
            local _, teamColor = GetTeamInfo(markerPlayer)
            color = teamColor
        end
        if markerColor ~= color then
            markerColor = color
            MarkerArrow.TextColor3 = color
            MarkerLabel.TextColor3 = color
            for _, piece in ipairs(MarkerParts) do
                piece.BackgroundColor3 = color
            end
        end
    end

    -- แอนิเมชัน: กรอบหดเข้าหาเป้าใน 0.25 วิ + เต้นเบาๆ, ลูกศรเด้งขึ้นลง
    local snap = math.max(0, 1 - (now - markerSince) / 0.25)
    local scale = 1 + snap * 0.9 + math.sin(now * 5) * 0.05
    MarkerBox.Size = UDim2.fromOffset(64 * scale, 64 * scale)
    MarkerArrow.Position = UDim2.new(0.5, 0, 0.5, -62 - snap * 20 + math.sin(now * 7) * 4)

    -- ชื่อ + ระยะ (อัปเดตข้อความเมื่อระยะเปลี่ยนเท่านั้น)
    local dist = math.floor((head.Position - Camera.CFrame.Position).Magnitude)
    if dist ~= markerDist then
        markerDist = dist
        local name = markerPlayer and markerPlayer.DisplayName or "TARGET"
        MarkerLabel.Text = string.format("%s  [%dm]", name, dist)
    end

    MarkerGui.Enabled = true
end

local COLOR_LOCK = Color3.fromRGB(90, 255, 130)
local COLOR_IDLE = Color3.fromRGB(255, 50, 50)

local function SetLockVisual(x, y, locked, head)
    if Settings.LockStyle == "TOD999HUB" then
        -- จุดเป้าซ่อนไว้ (โชว์เฉพาะตอนกำลังตั้งพิกัด) ใช้ลูกศรแทน
        CrosshairDot.Visible = isPickingCrosshair
        if locked and head then
            ShowMarker(head)
        else
            HideMarker()
        end
    else
        HideMarker()
        CrosshairDot.Visible = true
        CrosshairDot.Position = UDim2.fromOffset(x, y)
        CrosshairDot.BackgroundColor3 = locked and COLOR_LOCK or COLOR_IDLE
    end
end

-- // ปุ่มเปิด/ปิด HEAD LOCK (ลอย ลากได้)
local FloatingToggleBtn = New("TextButton", {
    Name = "FloatingHeadLockToggle",
    Position = UDim2.new(0.05, 0, 0.1, 0),
    Size = UDim2.new(0, 165, 0, 40),
    BackgroundColor3 = Color3.fromRGB(45, 25, 28),
    BorderColor3 = Color3.fromRGB(255, 80, 80),
    BorderSizePixel = 2,
    Font = Enum.Font.GothamBold,
    Text = "HEAD LOCK: OFF",
    TextColor3 = Color3.fromRGB(255, 90, 90),
    TextSize = 12,
    Active = true,
    Draggable = true,
}, ScreenGui)
Round(FloatingToggleBtn, 8)

local function RefreshToggleVisual()
    if Settings.Enabled then
        FloatingToggleBtn.Text = "HEAD LOCK: ON"
        FloatingToggleBtn.TextColor3 = Color3.fromRGB(90, 255, 130)
        FloatingToggleBtn.BackgroundColor3 = Color3.fromRGB(24, 48, 32)
        FloatingToggleBtn.BorderColor3 = Color3.fromRGB(90, 255, 130)
    else
        FloatingToggleBtn.Text = "HEAD LOCK: OFF"
        FloatingToggleBtn.TextColor3 = Color3.fromRGB(255, 90, 90)
        FloatingToggleBtn.BackgroundColor3 = Color3.fromRGB(45, 25, 28)
        FloatingToggleBtn.BorderColor3 = Color3.fromRGB(255, 80, 80)
        CrosshairDot.Visible = false
        HideMarker()
        LockedTarget = nil
    end
end

-- =========================================================================
-- // ตรรกะล็อก
-- =========================================================================
local function AimCameraAtWorldPos(worldPos, screenPos)
    local camPos = Camera.CFrame.Position
    local desiredDir = (worldPos - camPos).Unit

    local unitRay = Camera:ViewportPointToRay(screenPos.X, screenPos.Y)
    local currentLocalDir = Camera.CFrame:VectorToObjectSpace(unitRay.Direction.Unit)

    local toForward = CFrame.fromRotationBetweenVectors(currentLocalDir, Vector3.new(0, 0, -1))
    local lookAtCFrame = CFrame.lookAt(camPos, camPos + desiredDir)
    return lookAtCFrame * toForward:Inverse()
end

local function GetOriginPos()
    local char = LocalPlayer.Character
    local root = char and (char:FindFirstChild("HumanoidRootPart") or char:FindFirstChild("Head"))
    if root then
        return root.Position
    end
    return Camera.CFrame.Position
end

local function IsValidTargetHead(head)
    if not head or not head.Parent then return false end
    local char = head.Parent
    local player = Players:GetPlayerFromCharacter(char)
    if not player or IsTeammate(player) or not IsTeamAllowed(player) then
        return false
    end

    local humanoid = char:FindFirstChildOfClass("Humanoid")
    if not humanoid or humanoid.Health <= 0 then return false end

    return true
end

local function GetClosestPlayerHead()
    local closestHead = nil
    local shortestWorldDist = math.huge
    local originPos = GetOriginPos()
    local headOffsetVec = Vector3.new(0, Settings.HeadOffsetY, 0)
    local maxDist = Settings.MaxDistance

    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= LocalPlayer and not IsTeammate(player) and IsTeamAllowed(player) and player.Character then
            local char = player.Character
            local humanoid = char:FindFirstChildOfClass("Humanoid")
            local head = char:FindFirstChild("Head")

            if humanoid and humanoid.Health > 0 and head then
                local targetPos = head.Position + headOffsetVec
                local distFromPlayer = (targetPos - originPos).Magnitude

                if distFromPlayer <= maxDist and distFromPlayer < shortestWorldDist then
                    local _, onScreen = Camera:WorldToViewportPoint(targetPos)
                    if onScreen then
                        shortestWorldDist = distFromPlayer
                        closestHead = head
                    end
                end
            end
        end
    end

    return closestHead
end

-- ลูปล็อก: ผูกหลัง Camera script ของเกม และผูกเฉพาะตอนเปิดใช้งาน (ปิดอยู่ = ไม่กินเฟรม)
local nextScan = 0
local lockBound = false

local function LockStep()
    local now = os.clock()

    if not IsValidTargetHead(LockedTarget) then
        LockedTarget = nil
        if now >= nextScan then
            nextScan = now + Perf.TargetScanInterval
            LockedTarget = GetClosestPlayerHead()
        end
    end

    if LockedTarget then
        local targetPos = LockedTarget.Position + Vector3.new(0, Settings.HeadOffsetY, 0)
        local screenPos, onScreen = Camera:WorldToViewportPoint(targetPos)

        if onScreen then
            Camera.CFrame = AimCameraAtWorldPos(targetPos, Settings.CrosshairPos)
            SetLockVisual(screenPos.X, screenPos.Y, true, LockedTarget)
        else
            LockedTarget = nil
            SetLockVisual(Settings.CrosshairPos.X, Settings.CrosshairPos.Y, false)
        end
    else
        SetLockVisual(Settings.CrosshairPos.X, Settings.CrosshairPos.Y, false)
    end
end

local function SetLockEnabled(state)
    Settings.Enabled = state
    if state and not lockBound then
        nextScan = 0
        RunService:BindToRenderStep("TOD999_HeadLock", Enum.RenderPriority.Camera.Value + 1, LockStep)
        lockBound = true
    elseif not state and lockBound then
        RunService:UnbindFromRenderStep("TOD999_HeadLock")
        lockBound = false
    end
    RefreshToggleVisual()
end

Track(FloatingToggleBtn.MouseButton1Click:Connect(function()
    SetLockEnabled(not Settings.Enabled)
end))

-- =========================================================================
-- // หน้าต่างตั้งค่าหลัก
-- =========================================================================
local MainFrame = New("Frame", {
    Name = "MainFrame",
    Position = UDim2.new(0.05, 0, 0.2, 0),
    Size = UDim2.new(0, 250, 0, EXPANDED_HEIGHT),
    BackgroundColor3 = Color3.fromRGB(22, 22, 28),
    BorderSizePixel = 0,
    Active = true,
    Draggable = true,
}, ScreenGui)
Round(MainFrame, 10)
New("UIStroke", { Color = Color3.fromRGB(60, 60, 75), Thickness = 1.5 }, MainFrame)

local TopBar = New("Frame", {
    Name = "TopBar",
    Size = UDim2.new(1, 0, 0, 34),
    BackgroundColor3 = Color3.fromRGB(32, 32, 42),
    BorderSizePixel = 0,
}, MainFrame)
Round(TopBar, 10)

New("TextLabel", {
    Position = UDim2.new(0, 10, 0, 0),
    Size = UDim2.new(1, -75, 1, 0),
    BackgroundTransparency = 1,
    Font = Enum.Font.GothamBold,
    Text = "TOD999 HUB | SETTINGS",
    TextColor3 = Color3.fromRGB(240, 240, 250),
    TextSize = 12,
    TextXAlignment = Enum.TextXAlignment.Left,
}, TopBar)

local MinimizeBtn = New("TextButton", {
    Position = UDim2.new(1, -30, 0.5, -11),
    Size = UDim2.new(0, 22, 0, 22),
    BackgroundColor3 = Color3.fromRGB(50, 50, 65),
    Font = Enum.Font.GothamBold,
    Text = "-",
    TextColor3 = Color3.new(1, 1, 1),
    TextSize = 14,
}, TopBar)
Round(MinimizeBtn, 6)

local CloseBtn = New("TextButton", {
    Position = UDim2.new(1, -58, 0.5, -11),
    Size = UDim2.new(0, 22, 0, 22),
    BackgroundColor3 = Color3.fromRGB(80, 38, 44),
    Font = Enum.Font.GothamBold,
    Text = "X",
    TextColor3 = Color3.fromRGB(255, 140, 140),
    TextSize = 12,
}, TopBar)
Round(CloseBtn, 6)

local ContentFrame = New("Frame", {
    Name = "ContentFrame",
    Position = UDim2.new(0, 10, 0, 42),
    Size = UDim2.new(1, -20, 1, -50),
    BackgroundTransparency = 1,
}, MainFrame)

New("UIListLayout", {
    Padding = UDim.new(0, 7),
    SortOrder = Enum.SortOrder.LayoutOrder,
}, ContentFrame)

-- // แถวตั้งค่า CrosshairPos X, Y
local CrosshairRow = New("Frame", {
    LayoutOrder = 1,
    Size = UDim2.new(1, 0, 0, 50),
    BackgroundColor3 = Color3.fromRGB(30, 30, 38),
    BorderSizePixel = 0,
}, ContentFrame)
Round(CrosshairRow, 7)

New("TextLabel", {
    Position = UDim2.new(0, 8, 0, 4),
    Size = UDim2.new(1, -16, 0, 15),
    BackgroundTransparency = 1,
    Font = Enum.Font.GothamBold,
    Text = "CrosshairPos (X, Y)",
    TextColor3 = Color3.fromRGB(200, 200, 215),
    TextSize = 11,
    TextXAlignment = Enum.TextXAlignment.Left,
}, CrosshairRow)

local XBox = New("TextBox", {
    Position = UDim2.new(0, 8, 0, 22),
    Size = UDim2.new(0.46, -4, 0, 22),
    BackgroundColor3 = Color3.fromRGB(42, 42, 54),
    Font = Enum.Font.GothamBold,
    Text = tostring(math.floor(Settings.CrosshairPos.X)),
    TextColor3 = Color3.new(1, 1, 1),
    TextSize = 12,
    ClearTextOnFocus = false,
}, CrosshairRow)
Round(XBox, 5)

local YBox = New("TextBox", {
    Position = UDim2.new(0.54, 0, 0, 22),
    Size = UDim2.new(0.46, -8, 0, 22),
    BackgroundColor3 = Color3.fromRGB(42, 42, 54),
    Font = Enum.Font.GothamBold,
    Text = tostring(math.floor(Settings.CrosshairPos.Y)),
    TextColor3 = Color3.new(1, 1, 1),
    TextSize = 12,
    ClearTextOnFocus = false,
}, CrosshairRow)
Round(YBox, 5)

local function ApplyCrosshairPos(xVal, yVal)
    local roundedX = math.floor(xVal + 0.5)
    local roundedY = math.floor(yVal + 0.5)
    Settings.CrosshairPos = Vector2.new(roundedX, roundedY)
    XBox.Text = tostring(roundedX)
    YBox.Text = tostring(roundedY)
    CrosshairDot.Position = UDim2.fromOffset(roundedX, roundedY)
end

local function SyncCrosshairFromBoxes()
    local newX = tonumber(XBox.Text) or Settings.CrosshairPos.X
    local newY = tonumber(YBox.Text) or Settings.CrosshairPos.Y
    ApplyCrosshairPos(newX, newY)
end

Track(XBox.FocusLost:Connect(SyncCrosshairFromBoxes))
Track(YBox.FocusLost:Connect(SyncCrosshairFromBoxes))

-- // ปุ่มตั้งพิกัด: กด -> รอ 3 วินาที -> แตะหน้าจอ
local SetPosBtn = New("TextButton", {
    LayoutOrder = 2,
    Size = UDim2.new(1, 0, 0, 30),
    BackgroundColor3 = Color3.fromRGB(35, 55, 85),
    Font = Enum.Font.GothamBold,
    Text = "SET CROSSHAIR (3s -> TAP)",
    TextColor3 = Color3.new(1, 1, 1),
    TextSize = 11,
}, ContentFrame)
Round(SetPosBtn, 7)

Track(SetPosBtn.Activated:Connect(function()
    if isPickingCrosshair then return end
    isPickingCrosshair = true

    for remaining = 3, 1, -1 do
        SetPosBtn.Text = string.format("WAIT %ds...", remaining)
        task.wait(1)
    end

    SetPosBtn.Text = "TAP SCREEN NOW!"
    CrosshairDot.Visible = true
    CrosshairDot.BackgroundColor3 = Color3.fromRGB(255, 220, 0)

    local pickedPos = nil
    local conn
    conn = UserInputService.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
            pickedPos = Vector2.new(input.Position.X, input.Position.Y)
            if conn then
                conn:Disconnect()
                conn = nil
            end
        end
    end)

    local timeout = 8
    local elapsed = 0
    while not pickedPos and elapsed < timeout and not Unloaded do
        elapsed += RunService.RenderStepped:Wait()
    end

    if conn then
        conn:Disconnect()
    end
    if Unloaded then return end

    if pickedPos then
        ApplyCrosshairPos(pickedPos.X, pickedPos.Y)
        SetPosBtn.Text = string.format("SET: %d, %d", math.floor(Settings.CrosshairPos.X), math.floor(Settings.CrosshairPos.Y))
    else
        SetPosBtn.Text = "TIMEOUT! TRY AGAIN"
    end

    if not Settings.Enabled then
        CrosshairDot.Visible = false
    end

    task.wait(1.5)
    if Unloaded then return end
    SetPosBtn.Text = "SET CROSSHAIR (3s -> TAP)"
    isPickingCrosshair = false
end))

-- // แถว Team Check / ESP
local ToggleRow = New("Frame", {
    LayoutOrder = 3,
    Size = UDim2.new(1, 0, 0, 28),
    BackgroundTransparency = 1,
}, ContentFrame)

local TeamCheckBtn = New("TextButton", {
    Size = UDim2.new(0.49, -2, 1, 0),
    Font = Enum.Font.GothamBold,
    TextSize = 11,
}, ToggleRow)
Round(TeamCheckBtn, 6)

local EspToggleBtn = New("TextButton", {
    Position = UDim2.new(0.51, 2, 0, 0),
    Size = UDim2.new(0.49, -2, 1, 0),
    Font = Enum.Font.GothamBold,
    TextSize = 11,
}, ToggleRow)
Round(EspToggleBtn, 6)

local function RefreshFeatureButtons()
    if Settings.TeamCheck then
        TeamCheckBtn.Text = "TEAM CHECK: ON"
        TeamCheckBtn.BackgroundColor3 = Color3.fromRGB(26, 54, 38)
        TeamCheckBtn.TextColor3 = Color3.fromRGB(110, 255, 145)
    else
        TeamCheckBtn.Text = "TEAM CHECK: OFF"
        TeamCheckBtn.BackgroundColor3 = Color3.fromRGB(54, 28, 32)
        TeamCheckBtn.TextColor3 = Color3.fromRGB(255, 110, 110)
    end

    if Settings.ESP then
        EspToggleBtn.Text = "ESP: ON"
        EspToggleBtn.BackgroundColor3 = Color3.fromRGB(28, 46, 68)
        EspToggleBtn.TextColor3 = Color3.fromRGB(120, 200, 255)
    else
        EspToggleBtn.Text = "ESP: OFF"
        EspToggleBtn.BackgroundColor3 = Color3.fromRGB(42, 42, 52)
        EspToggleBtn.TextColor3 = Color3.fromRGB(180, 180, 195)
        for player in pairs(EspObjects) do
            RemoveESP(player)
        end
    end
end

Track(TeamCheckBtn.MouseButton1Click:Connect(function()
    Settings.TeamCheck = not Settings.TeamCheck
    if LockedTarget and not IsValidTargetHead(LockedTarget) then
        LockedTarget = nil
    end
    RefreshFeatureButtons()
end))

Track(EspToggleBtn.MouseButton1Click:Connect(function()
    Settings.ESP = not Settings.ESP
    RefreshFeatureButtons()
    if Settings.ESP then
        RefreshAllESP()
    end
end))

RefreshFeatureButtons()

-- // ช่องตัวเลข
local function CreateNumberSetting(order, labelText, initialVal, onChanged)
    local Row = New("Frame", {
        LayoutOrder = order,
        Size = UDim2.new(1, 0, 0, 26),
        BackgroundColor3 = Color3.fromRGB(30, 30, 38),
        BorderSizePixel = 0,
    }, ContentFrame)
    Round(Row, 6)

    New("TextLabel", {
        Position = UDim2.new(0, 8, 0, 0),
        Size = UDim2.new(0.58, -8, 1, 0),
        BackgroundTransparency = 1,
        Font = Enum.Font.Gotham,
        Text = labelText,
        TextColor3 = Color3.fromRGB(210, 210, 225),
        TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, Row)

    local Box = New("TextBox", {
        Position = UDim2.new(0.60, 0, 0.15, 0),
        Size = UDim2.new(0.37, 0, 0.7, 0),
        BackgroundColor3 = Color3.fromRGB(42, 42, 54),
        Font = Enum.Font.GothamBold,
        Text = tostring(initialVal),
        TextColor3 = Color3.new(1, 1, 1),
        TextSize = 11,
        ClearTextOnFocus = false,
    }, Row)
    Round(Box, 4)

    local lastGood = initialVal
    Track(Box.FocusLost:Connect(function()
        local num = tonumber(Box.Text)
        if num then
            lastGood = num
            onChanged(num)
            Box.Text = tostring(num)
        else
            Box.Text = tostring(lastGood)
        end
    end))

    return Box
end

CreateNumberSetting(4, "MaxDistance", Settings.MaxDistance, function(val)
    Settings.MaxDistance = math.max(10, val)
end)

CreateNumberSetting(5, "HeadOffsetY", Settings.HeadOffsetY, function(val)
    Settings.HeadOffsetY = val
end)

-- // ปุ่มสลับสไตล์ LOCK / ESP: NORMAL <-> TOD999HUB (ลูกศรชี้ลงสีตามทีม)
local StyleRow = New("Frame", {
    Name = "StyleRow",
    LayoutOrder = 6,
    Size = UDim2.new(1, 0, 0, 28),
    BackgroundTransparency = 1,
}, ContentFrame)

local StyleBtn = New("TextButton", {
    Name = "LockStyleBtn",
    Size = UDim2.new(0.5, -2, 1, 0),
    Font = Enum.Font.GothamBold,
    TextSize = 10,
}, StyleRow)
Round(StyleBtn, 6)

local EspStyleBtn = New("TextButton", {
    Name = "EspStyleBtn",
    Position = UDim2.new(0.5, 2, 0, 0),
    Size = UDim2.new(0.5, -2, 1, 0),
    Font = Enum.Font.GothamBold,
    TextSize = 10,
}, StyleRow)
Round(EspStyleBtn, 6)

local function PaintStyleBtn(btn, label, isHub)
    if isHub then
        btn.Text = label .. ": TOD999HUB"
        btn.BackgroundColor3 = Color3.fromRGB(12, 12, 14)
        btn.TextColor3 = Color3.fromRGB(235, 235, 245)
    else
        btn.Text = label .. ": NORMAL"
        btn.BackgroundColor3 = Color3.fromRGB(42, 42, 52)
        btn.TextColor3 = Color3.fromRGB(180, 180, 195)
    end
end

local function RefreshStyleBtn()
    PaintStyleBtn(StyleBtn, "LOCK", Settings.LockStyle == "TOD999HUB")
    PaintStyleBtn(EspStyleBtn, "ESP", Settings.EspStyle == "TOD999HUB")
end

Track(StyleBtn.MouseButton1Click:Connect(function()
    Settings.LockStyle = (Settings.LockStyle == "Normal") and "TOD999HUB" or "Normal"
    RefreshStyleBtn()
end))

Track(EspStyleBtn.MouseButton1Click:Connect(function()
    Settings.EspStyle = (Settings.EspStyle == "Normal") and "TOD999HUB" or "Normal"
    RefreshStyleBtn()
    if Settings.ESP then
        RefreshAllESP()
    end
end))

RefreshStyleBtn()

-- =========================================================================
-- // Team Filter UI
-- =========================================================================
local TeamFilterContainer = New("Frame", {
    Name = "TeamFilterContainer",
    LayoutOrder = 7,
    Size = UDim2.new(1, 0, 0, 95),
    BackgroundColor3 = Color3.fromRGB(28, 28, 36),
    BorderSizePixel = 0,
}, ContentFrame)
Round(TeamFilterContainer, 7)

New("TextLabel", {
    Position = UDim2.new(0, 8, 0, 3),
    Size = UDim2.new(1, -16, 0, 16),
    BackgroundTransparency = 1,
    Font = Enum.Font.GothamBold,
    Text = "TEAM FILTER (CLICK TO TOGGLE)",
    TextColor3 = Color3.fromRGB(185, 185, 205),
    TextSize = 10,
    TextXAlignment = Enum.TextXAlignment.Left,
}, TeamFilterContainer)

local TeamScroll = New("ScrollingFrame", {
    Position = UDim2.new(0, 6, 0, 21),
    Size = UDim2.new(1, -12, 1, -26),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    ScrollBarThickness = 3,
    AutomaticCanvasSize = Enum.AutomaticSize.Y,
    CanvasSize = UDim2.new(0, 0, 0, 0),
}, TeamFilterContainer)

New("UIListLayout", {
    Padding = UDim.new(0, 4),
    SortOrder = Enum.SortOrder.Name,
}, TeamScroll)

local function UpdateTeamButtonVisual(btn, teamName, teamColor)
    local allowed = Settings.AllowedTeams[teamName]
    if allowed then
        btn.BackgroundColor3 = Color3.fromRGB(30, 52, 40)
        btn.Text = string.format("[LOCK] %s", teamName)
        btn.TextColor3 = teamColor or Color3.fromRGB(120, 255, 150)
    else
        btn.BackgroundColor3 = Color3.fromRGB(48, 30, 34)
        btn.Text = string.format("[SKIP] %s", teamName)
        btn.TextColor3 = Color3.fromRGB(160, 160, 175)
    end
end

local function RefreshTeamFilterList()
    local activeTeams = {}

    for _, team in ipairs(Teams:GetTeams()) do
        local color = team.TeamColor and team.TeamColor.Color or Color3.fromRGB(220, 220, 235)
        activeTeams[team.Name] = color
    end

    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= LocalPlayer then
            local tName, tColor = GetTeamInfo(player)
            if not activeTeams[tName] then
                activeTeams[tName] = tColor
            end
        end
    end

    for teamName, btn in pairs(TeamButtons) do
        if not activeTeams[teamName] then
            btn:Destroy()
            TeamButtons[teamName] = nil
        end
    end

    for teamName, teamColor in pairs(activeTeams) do
        if Settings.AllowedTeams[teamName] == nil then
            Settings.AllowedTeams[teamName] = true
        end

        local btn = TeamButtons[teamName]
        if not btn then
            btn = New("TextButton", {
                Name = teamName,
                Size = UDim2.new(1, -4, 0, 22),
                Font = Enum.Font.GothamBold,
                TextSize = 11,
                TextXAlignment = Enum.TextXAlignment.Left,
            }, TeamScroll)

            New("UIPadding", { PaddingLeft = UDim.new(0, 8) }, btn)
            Round(btn, 5)

            btn.MouseButton1Click:Connect(function()
                Settings.AllowedTeams[teamName] = not Settings.AllowedTeams[teamName]
                UpdateTeamButtonVisual(btn, teamName, teamColor)
                if LockedTarget and not IsValidTargetHead(LockedTarget) then
                    LockedTarget = nil
                end
            end)

            TeamButtons[teamName] = btn
        end
        UpdateTeamButtonVisual(btn, teamName, teamColor)
    end
end

-- รวมการรีเฟรชหลายครั้งในเฟรมเดียวให้เหลือครั้งเดียว (กันกระตุกตอนมีคนเข้า/ออก/เปลี่ยนทีมพร้อมกัน)
local teamRefreshQueued = false
local function RequestTeamRefresh()
    if teamRefreshQueued then return end
    teamRefreshQueued = true
    task.defer(function()
        teamRefreshQueued = false
        if not Unloaded then
            RefreshTeamFilterList()
        end
    end)
end

local function HookPlayer(player)
    if player == LocalPlayer then return end
    Track(player.CharacterRemoving:Connect(function()
        RemoveESP(player)
    end))
    Track(player:GetPropertyChangedSignal("Team"):Connect(RequestTeamRefresh))
    Track(player:GetPropertyChangedSignal("TeamColor"):Connect(RequestTeamRefresh))
end

for _, plr in ipairs(Players:GetPlayers()) do
    HookPlayer(plr)
end
Track(Players.PlayerAdded:Connect(function(plr)
    HookPlayer(plr)
    RequestTeamRefresh()
end))
Track(Players.PlayerRemoving:Connect(function(plr)
    RemoveESP(plr)
    RequestTeamRefresh()
end))
Track(Teams.ChildAdded:Connect(RequestTeamRefresh))
Track(Teams.ChildRemoved:Connect(RequestTeamRefresh))

RefreshTeamFilterList()

-- // ย่อ/ขยายหน้าต่าง
local isMinimized = false
Track(MinimizeBtn.MouseButton1Click:Connect(function()
    isMinimized = not isMinimized
    ContentFrame.Visible = not isMinimized
    if isMinimized then
        MainFrame.Size = UDim2.new(0, 250, 0, 34)
        MinimizeBtn.Text = "+"
    else
        MainFrame.Size = UDim2.new(0, 250, 0, EXPANDED_HEIGHT)
        MinimizeBtn.Text = "-"
    end
end))

-- =========================================================================
-- // ANTI-FREEZE / ANTI-LAG (แบบสมดุล)
-- =========================================================================
local original = setmetatable({}, { __mode = "k" })
local savedLighting = {}
local queue, qHead, qTail = {}, 1, 0
local lastFps = 60

local EffectClasses = {
    ParticleEmitter = true, Trail = true, Smoke = true, Fire = true, Sparkles = true,
}

local function IsCharacterPart(inst)
    local model = inst:FindFirstAncestorOfClass("Model")
    return model ~= nil and model:FindFirstChildOfClass("Humanoid") ~= nil
end

local function ProcessInstance(inst)
    if not inst or not inst.Parent then return end
    if EffectClasses[inst.ClassName] then
        if AntiLag.Particles then
            if original[inst] == nil then original[inst] = { Enabled = inst.Enabled } end
            inst.Enabled = false
        end
    elseif AntiLag.SimplifyParts and inst:IsA("BasePart") and not inst:IsA("Terrain") then
        if not IsCharacterPart(inst) then
            if original[inst] == nil then
                original[inst] = {
                    Material = inst.Material,
                    Reflectance = inst.Reflectance,
                    CastShadow = inst.CastShadow,
                }
            end
            inst.Material = Enum.Material.SmoothPlastic
            inst.Reflectance = 0
            inst.CastShadow = false
        end
    end
end

local function Enqueue(inst)
    qTail += 1
    queue[qTail] = inst
end

-- ประมวลผลคิวตามงบเวลาต่อเฟรม ไม่ให้เฟรมค้างตอนมีของเกิดใหม่เยอะๆ
local function ProcessQueue()
    local t0 = os.clock()
    while qHead <= qTail do
        local inst = queue[qHead]
        queue[qHead] = nil
        qHead += 1
        pcall(ProcessInstance, inst)
        if os.clock() - t0 >= AntiLag.FrameBudget then break end
    end
    if qHead > qTail then qHead, qTail = 1, 0 end
end

local function ApplyLighting()
    if AntiLag.Shadows then
        pcall(function()
            if savedLighting.Shadows == nil then savedLighting.Shadows = Lighting.GlobalShadows end
            Lighting.GlobalShadows = false
        end)
    end
    pcall(function()
        if savedLighting.Quality == nil then savedLighting.Quality = settings().Rendering.QualityLevel end
        settings().Rendering.QualityLevel = AntiLag.QualityLevel
    end)
    if AntiLag.Effects then
        for _, e in ipairs(Lighting:GetChildren()) do
            if e:IsA("PostEffect") and e.Enabled then
                if original[e] == nil then original[e] = { Enabled = true } end
                e.Enabled = false
            end
        end
    end
end

local function RestoreAntiLag()
    local list = {}
    for inst, data in pairs(original) do
        list[#list + 1] = { inst, data }
    end
    table.clear(original)

    for i, item in ipairs(list) do
        pcall(function()
            local inst, data = item[1], item[2]
            if inst and inst.Parent then
                for prop, val in pairs(data) do
                    inst[prop] = val
                end
            end
        end)
        if i % 300 == 0 then task.wait() end
    end

    pcall(function()
        if savedLighting.Shadows ~= nil then Lighting.GlobalShadows = savedLighting.Shadows end
    end)
    pcall(function()
        if savedLighting.Quality ~= nil then settings().Rendering.QualityLevel = savedLighting.Quality end
    end)
    savedLighting = {}
end

local AntiLagBtn = New("TextButton", {
    Name = "AntiLagToggle",
    Position = UDim2.new(0.05, 175, 0.1, 0),
    Size = UDim2.new(0, 150, 0, 40),
    Font = Enum.Font.GothamBold,
    TextSize = 11,
    Active = true,
    Draggable = true,
}, ScreenGui)
Round(AntiLagBtn, 8)

local function RefreshAntiLagBtn()
    if AntiLag.Enabled then
        AntiLagBtn.Text = string.format("ANTI-LAG: ON | %d FPS", lastFps)
        AntiLagBtn.TextColor3 = Color3.fromRGB(120, 200, 255)
        AntiLagBtn.BackgroundColor3 = Color3.fromRGB(28, 46, 68)
    else
        AntiLagBtn.Text = string.format("ANTI-LAG: OFF | %d FPS", lastFps)
        AntiLagBtn.TextColor3 = Color3.fromRGB(180, 180, 195)
        AntiLagBtn.BackgroundColor3 = Color3.fromRGB(42, 42, 52)
    end
end

local function SetAntiLag(state)
    AntiLag.Enabled = state
    if state then
        ApplyLighting()
        task.spawn(function()
            for _, d in ipairs(workspace:GetDescendants()) do
                Enqueue(d)
            end
        end)
    else
        queue, qHead, qTail = {}, 1, 0
        Perf.EspInterval = 0.15
        task.spawn(RestoreAntiLag)
    end
    RefreshAntiLagBtn()
end

Track(AntiLagBtn.MouseButton1Click:Connect(function()
    SetAntiLag(not AntiLag.Enabled)
end))

Track(workspace.DescendantAdded:Connect(function(d)
    if AntiLag.Enabled then Enqueue(d) end
end))
Track(Lighting.ChildAdded:Connect(function()
    if AntiLag.Enabled then task.defer(ApplyLighting) end
end))

-- =========================================================================
-- // ลูปรอง (Heartbeat): คิว Anti-Lag + วัด FPS + ESP แบบปรับความถี่เอง
-- =========================================================================
local fpsAcc, fpsFrames, lightingTimer, espTimer = 0, 0, 0, 0

Track(RunService.Heartbeat:Connect(function(dt)
    if AntiLag.Enabled then
        ProcessQueue()
        lightingTimer += dt
        if lightingTimer >= 2 then
            lightingTimer = 0
            pcall(ApplyLighting)
        end
    end

    fpsAcc += dt
    fpsFrames += 1
    if fpsAcc >= 1 then
        lastFps = math.floor(fpsFrames / fpsAcc + 0.5)
        fpsAcc, fpsFrames = 0, 0

        if AntiLag.Enabled then
            if lastFps < AntiLag.LowFps then
                Perf.EspInterval = 0.5
            elseif lastFps < AntiLag.MidFps then
                Perf.EspInterval = 0.3
            else
                Perf.EspInterval = 0.15
            end
        end
        RefreshAntiLagBtn()
    end

    if Settings.ESP then
        espTimer += dt
        if espTimer >= Perf.EspInterval then
            espTimer = 0
            RefreshAllESP()
        end
    end
end))

-- =========================================================================
-- // ปิดสคริปต์ (ปุ่ม X หรือรันสคริปต์ซ้ำ)
-- =========================================================================
local function Unload()
    if Unloaded then return end
    Unloaded = true

    if lockBound then
        pcall(function() RunService:UnbindFromRenderStep("TOD999_HeadLock") end)
        lockBound = false
    end
    Settings.Enabled = false

    for _, c in ipairs(Connections) do
        pcall(function() c:Disconnect() end)
    end
    for player in pairs(EspObjects) do
        RemoveESP(player)
    end

    AntiLag.Enabled = false
    queue, qHead, qTail = {}, 1, 0
    task.spawn(RestoreAntiLag)

    pcall(function() MarkerGui:Destroy() end)
    pcall(function() ScreenGui:Destroy() end)
    if env.TOD999_HUB_UNLOAD == Unload then
        env.TOD999_HUB_UNLOAD = nil
    end
end

env.TOD999_HUB_UNLOAD = Unload
CloseBtn.MouseButton1Click:Connect(Unload)

-- // เริ่มต้น
RefreshToggleVisual()
SetAntiLag(AntiLag.Enabled)
