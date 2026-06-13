-- ============================================================================
-- 跳一跳 + 射击 + Roguelike 混合游戏
-- P1: 波次系统 + Buff系统 + 2格平台显示
-- ============================================================================

local UI = require("urhox-libs/UI")
local Config = require("Config")
local EnemySystem = require("EnemySystem")
local CombatSystem = require("CombatSystem")
local WaveSystem = require("WaveSystem")
local BuffSystem = require("BuffSystem")

-- ============================================================================
-- 全局变量
-- ============================================================================
---@type Scene|nil
local scene_ = nil
---@type Node|nil
local cameraNode_ = nil

-- 等距相机下的方向映射（屏幕方向→世界方向）
local DIR_FORWARD = Vector3(0.707, 0, 0.707)   -- 屏幕上方
local DIR_BACK    = Vector3(-0.707, 0, -0.707)  -- 屏幕下方
local DIR_LEFT    = Vector3(-0.707, 0, 0.707)   -- 屏幕左方
local DIR_RIGHT   = Vector3(0.707, 0, -0.707)   -- 屏幕右方

-- 游戏状态
local STATE_IDLE = 1
local STATE_CHARGING = 2
local STATE_JUMPING = 3
local STATE_LANDED = 4
local STATE_GAMEOVER = 5

local gameState_ = STATE_IDLE
local score_ = 0
local bestScore_ = 0
local combo_ = 0
local chargePower_ = 0
---@type Vector3|nil
local jumpDirection_ = nil

-- HP 系统
local playerHP_ = Config.PlayerMaxHP
local invincibleTimer_ = 0  -- 无敌时间倒计时

-- 节点引用
---@type Node|nil
local playerNode_ = nil
---@type Node|nil
local playerBodyNode_ = nil
local platforms_ = {}        -- {node, position, size}[]
local currentPlatformIndex_ = 1

-- 跳跃物理
---@type Vector3
local playerVelocity_ = Vector3(0, 0, 0)
local isOnGround_ = true

-- 相机目标
---@type Vector3
local cameraTarget_ = Vector3(0, 0, 0)

-- UI 引用
---@type Widget|nil
local scoreLabel_ = nil
---@type Widget|nil
local hpLabel_ = nil
---@type Widget|nil
local powerBar_ = nil
---@type Widget|nil
local gameOverPanel_ = nil
---@type Widget|nil
local finalScoreLabel_ = nil
---@type Widget|nil
local bestScoreLabel_ = nil
---@type Widget|nil
local hintLabel_ = nil
---@type Widget|nil
local waveLabel_ = nil
---@type Widget|nil
local centerPrompt_ = nil
---@type Widget|nil
local buffLabel_ = nil
---@type Widget|nil
local shieldIcon_ = nil

-- 着陆动画
local landTimer_ = 0

-- 中央提示动画
local promptTimer_ = 0
local promptText_ = ""

-- 平台颜色
local platformColors_ = {
    Color(0.85, 0.45, 0.35, 1.0),
    Color(0.35, 0.75, 0.55, 1.0),
    Color(0.40, 0.55, 0.85, 1.0),
    Color(0.80, 0.70, 0.30, 1.0),
    Color(0.70, 0.45, 0.80, 1.0),
    Color(0.85, 0.55, 0.65, 1.0),
}

-- ============================================================================
-- 生命周期
-- ============================================================================

function Start()
    graphics.windowTitle = "Jump & Shoot"

    InitUI()
    CreateScene()
    SetupCamera()
    CreatePlayer()

    -- 初始化子系统（必须在 GenerateInitialPlatforms 之前，因为平台生成会调用 BuffSystem）
    EnemySystem.Init(scene_)
    CombatSystem.Init(scene_, {
        onPlayerHit = OnPlayerHit,
        onEnemyKill = OnEnemyKill,
    })
    WaveSystem.Init({
        onWaveStart = OnWaveStart,
        onWaveCleared = OnWaveCleared,
    })
    BuffSystem.Init(scene_, {
        onBuffPickup = OnBuffPickup,
        onBuffClear = OnBuffClear,
        onHeal = OnHeal,
        onShieldBreak = OnShieldBreak,
    })

    GenerateInitialPlatforms()

    CreateGameUI()
    SubscribeToEvents()

    print("=== Jump & Shoot Game Started (Wave+Buff) ===")
    print(string.format("[CONFIG] platformSize=%.1f, gap=%.1f, maxHP=%d", Config.PlatformSize, Config.PlatformGap, Config.PlayerMaxHP))
end

function Stop()
    UI.Shutdown()
end

-- ============================================================================
-- 场景创建
-- ============================================================================

function CreateScene()
    scene_ = Scene()
    scene_:CreateComponent("Octree")

    local lightGroupFile = cache:GetResource("XMLFile", "LightGroup/Daytime.xml")
    local lightGroup = scene_:CreateChild("LightGroup")
    lightGroup:LoadXML(lightGroupFile:GetRoot())

    local light = lightGroup:GetComponent("Light", true)
    if light then
        light.brightness = 3.5
    end
end

function SetupCamera()
    cameraNode_ = scene_:CreateChild("Camera")
    local camera = cameraNode_:CreateComponent("Camera")
    camera.nearClip = 0.1
    camera.farClip = 200.0
    camera.fov = 40.0

    cameraNode_.position = Vector3(-Config.CameraDistance * 0.35, Config.CameraHeight, -Config.CameraDistance * 0.35)
    cameraNode_:LookAt(Vector3(0, 0, 0))

    local viewport = Viewport:new(scene_, camera)
    renderer:SetViewport(0, viewport)
    renderer.hdrRendering = true
end

-- ============================================================================
-- 玩家创建
-- ============================================================================

function CreatePlayer()
    playerNode_ = scene_:CreateChild("Player")
    playerNode_.position = Vector3(0, Config.PlatformHeight + Config.PlayerHeight * 0.5, 0)

    playerBodyNode_ = playerNode_:CreateChild("Body")

    -- 身体（圆柱）
    local bodyNode = playerBodyNode_:CreateChild("BodyMesh")
    local bodyModel = bodyNode:CreateComponent("StaticModel")
    bodyModel:SetModel(cache:GetResource("Model", "Models/Cylinder.mdl"))
    bodyNode.scale = Vector3(Config.PlayerSize, Config.PlayerHeight * 0.7, Config.PlayerSize)

    local bodyMat = Material:new()
    bodyMat:SetTechnique(0, cache:GetResource("Technique", "Techniques/PBR/PBRNoTexture.xml"))
    bodyMat:SetShaderParameter("MatDiffColor", Variant(Color(0.2, 0.2, 0.2, 1.0)))
    bodyMat:SetShaderParameter("Metallic", Variant(0.0))
    bodyMat:SetShaderParameter("Roughness", Variant(0.8))
    bodyModel:SetMaterial(bodyMat)
    bodyModel.castShadows = true

    -- 头部（球）
    local headNode = playerBodyNode_:CreateChild("HeadMesh")
    local headModel = headNode:CreateComponent("StaticModel")
    headModel:SetModel(cache:GetResource("Model", "Models/Sphere.mdl"))
    headNode.scale = Vector3(Config.PlayerSize * 0.85, Config.PlayerSize * 0.85, Config.PlayerSize * 0.85)
    headNode.position = Vector3(0, Config.PlayerHeight * 0.45, 0)

    local headMat = Material:new()
    headMat:SetTechnique(0, cache:GetResource("Technique", "Techniques/PBR/PBRNoTexture.xml"))
    headMat:SetShaderParameter("MatDiffColor", Variant(Color(0.95, 0.95, 0.95, 1.0)))
    headMat:SetShaderParameter("Metallic", Variant(0.0))
    headMat:SetShaderParameter("Roughness", Variant(0.5))
    headModel:SetMaterial(headMat)
    headModel.castShadows = true
end

-- ============================================================================
-- 平台生成 (2格子系统)
-- 始终保持 2 个平台：当前 + 下一个
-- 着陆时删除旧平台，生成新的下一个
-- ============================================================================

function CreatePlatform(position, size)
    local node = scene_:CreateChild("Platform")
    node.position = position

    local model = node:CreateComponent("StaticModel")
    model:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
    node.scale = Vector3(size, Config.PlatformHeight, size)

    local colorIdx = math.random(1, #platformColors_)
    local color = platformColors_[colorIdx]

    local mat = Material:new()
    mat:SetTechnique(0, cache:GetResource("Technique", "Techniques/PBR/PBRNoTexture.xml"))
    mat:SetShaderParameter("MatDiffColor", Variant(color))
    mat:SetShaderParameter("Metallic", Variant(0.0))
    mat:SetShaderParameter("Roughness", Variant(0.6))
    model:SetMaterial(mat)
    model.castShadows = true

    local platformData = {
        node = node,
        position = position,
        size = size,
    }
    table.insert(platforms_, platformData)
    return platformData
end

function GenerateInitialPlatforms()
    -- 创建第一个平台（起始）
    CreatePlatform(Vector3(0, 0, 0), Config.PlatformSize)
    -- 创建第二个平台（下一个目标）
    GenerateNextPlatform()
end

function GenerateNextPlatform()
    local lastPlatform = platforms_[#platforms_]
    local lastPos = lastPlatform.position

    -- 随机方向（X或Z轴），间距固定
    local direction
    if math.random() < 0.3 then
        direction = Vector3(1, 0, 0)
    else
        direction = Vector3(0, 0, 1)
    end

    local newPlatform = CreatePlatform(lastPos + direction * Config.PlatformGap, Config.PlatformSize)
end

--- 着陆后维护平台：保留身后可见的旧平台，生成新目标
function MaintainTwoPlatforms()
    -- 只删除超出保留数量的旧平台（保留当前平台之前 KeepBehind 个）
    local maxBehind = Config.PlatformKeepBehind
    while currentPlatformIndex_ > maxBehind + 1 do
        local old = table.remove(platforms_, 1)
        if old.node then old.node:Remove() end
        currentPlatformIndex_ = currentPlatformIndex_ - 1
    end

    -- 确保当前平台之后至少有 1 个目标平台
    while #platforms_ < currentPlatformIndex_ + 1 do
        GenerateNextPlatform()
    end
end

-- ============================================================================
-- UI
-- ============================================================================

function InitUI()
    UI.Init({
        fonts = {
            { family = "sans", weights = {
                normal = "Fonts/MiSans-Regular.ttf",
            } }
        },
        scale = UI.Scale.DEFAULT,
    })
end

function CreateGameUI()
    -- 分数（顶部居中）
    scoreLabel_ = UI.Label {
        text = "0",
        fontSize = 52,
        fontWeight = "bold",
        fontColor = { 255, 255, 255, 240 },
        position = "absolute",
        top = 60,
        left = 0,
        right = 0,
        textAlign = "center",
    }

    -- 波次显示（分数下方）
    waveLabel_ = UI.Label {
        text = "",
        fontSize = 16,
        fontColor = { 200, 200, 255, 200 },
        position = "absolute",
        top = 118,
        left = 0,
        right = 0,
        textAlign = "center",
    }

    -- HP 显示（顶部左侧）
    hpLabel_ = UI.Label {
        text = GetHPText(),
        fontSize = 20,
        fontColor = { 255, 80, 80, 240 },
        position = "absolute",
        top = 150,
        left = 20,
    }

    -- 护盾状态
    shieldIcon_ = UI.Label {
        text = "",
        fontSize = 18,
        fontColor = { 200, 200, 255, 240 },
        position = "absolute",
        top = 175,
        left = 20,
    }

    -- Buff 提示（顶部右侧）
    buffLabel_ = UI.Label {
        text = "",
        fontSize = 14,
        fontColor = { 255, 220, 100, 220 },
        position = "absolute",
        top = 150,
        right = 20,
        textAlign = "right",
    }

    -- 中央提示（Wave N / CLEAR!）
    centerPrompt_ = UI.Label {
        text = "",
        fontSize = 32,
        fontWeight = "bold",
        fontColor = { 255, 255, 255, 0 },
        position = "absolute",
        top = "40%",
        left = 0,
        right = 0,
        textAlign = "center",
    }

    -- 蓄力提示
    hintLabel_ = UI.Label {
        text = "按住屏幕蓄力，松开跳跃",
        fontSize = 15,
        fontColor = { 255, 255, 255, 150 },
        position = "absolute",
        bottom = 110,
        left = 0,
        right = 0,
        textAlign = "center",
    }

    -- 蓄力条
    powerBar_ = UI.Panel {
        position = "absolute",
        bottom = 60,
        left = "15%",
        width = "70%",
        height = 12,
        borderRadius = 6,
        backgroundColor = { 255, 255, 255, 60 },
        children = {
            UI.Panel {
                id = "powerFill",
                width = "0%",
                height = "100%",
                borderRadius = 6,
                backgroundColor = { 255, 120, 50, 240 },
            }
        }
    }

    -- 游戏结束面板
    finalScoreLabel_ = UI.Label {
        text = "0",
        fontSize = 56,
        fontWeight = "bold",
        fontColor = { 50, 50, 50, 255 },
        textAlign = "center",
    }
    bestScoreLabel_ = UI.Label {
        text = "最高: 0",
        fontSize = 18,
        fontColor = { 120, 120, 120, 255 },
        textAlign = "center",
        marginTop = 8,
    }

    gameOverPanel_ = UI.Panel {
        position = "absolute",
        top = 0, left = 0, right = 0, bottom = 0,
        justifyContent = "center",
        alignItems = "center",
        backgroundColor = { 255, 255, 255, 200 },
        visible = false,
        children = {
            UI.Panel {
                width = 260,
                padding = 30,
                borderRadius = 16,
                backgroundColor = { 255, 255, 255, 255 },
                alignItems = "center",
                children = {
                    UI.Label {
                        text = "游戏结束",
                        fontSize = 22,
                        fontColor = { 80, 80, 80, 255 },
                        textAlign = "center",
                    },
                    UI.Panel { height = 16 },
                    finalScoreLabel_,
                    bestScoreLabel_,
                    UI.Panel { height = 24 },
                    UI.Button {
                        text = "再来一局",
                        variant = "primary",
                        width = 160,
                        height = 44,
                        onClick = function(self)
                            RestartGame()
                        end,
                    },
                }
            }
        }
    }

    local root = UI.Panel {
        width = "100%",
        height = "100%",
        pointerEvents = "box-none",
        children = {
            scoreLabel_,
            waveLabel_,
            hpLabel_,
            shieldIcon_,
            buffLabel_,
            centerPrompt_,
            hintLabel_,
            powerBar_,
            gameOverPanel_,
        }
    }
    UI.SetRoot(root)
end

function GetHPText()
    local hearts = ""
    for i = 1, Config.PlayerMaxHP do
        if i <= playerHP_ then
            hearts = hearts .. "♥"
        else
            hearts = hearts .. "♡"
        end
    end
    return hearts
end

-- ============================================================================
-- 事件处理
-- ============================================================================

function SubscribeToEvents()
    SubscribeToEvent("Update", "HandleUpdate")
    SubscribeToEvent("TouchBegin", "HandleTouchBegin")
    SubscribeToEvent("TouchEnd", "HandleTouchEnd")
end

---@param eventType string
---@param eventData UpdateEventData
function HandleUpdate(eventType, eventData)
    local dt = eventData["TimeStep"]:GetFloat()

    HandleInput(dt)
    UpdateGame(dt)
    UpdateCamera(dt)
    UpdatePrompt(dt)

    -- 战斗+波次+Buff 更新（非GameOver时）
    if gameState_ ~= STATE_GAMEOVER and playerNode_ then
        -- 无敌时间倒计时
        if invincibleTimer_ > 0 then
            invincibleTimer_ = invincibleTimer_ - dt
            -- 闪烁效果
            local blink = math.floor(invincibleTimer_ * 8) % 2 == 0
            if playerBodyNode_ then
                playerBodyNode_:SetEnabled(blink)
            end
            if invincibleTimer_ <= 0 then
                invincibleTimer_ = 0
                if playerBodyNode_ then
                    playerBodyNode_:SetEnabled(true)
                end
            end
        end

        -- 敌人锚点跟随当前平台
        local curPlatform = platforms_[currentPlatformIndex_]
        if curPlatform then
            EnemySystem.SetAnchorPosition(curPlatform.position)
        end
        EnemySystem.Update(dt)

        -- 战斗系统：着地时可射击
        CombatSystem.SetCanShoot(isOnGround_ and WaveSystem.IsFighting())
        CombatSystem.Update(dt, playerNode_.position)

        -- 波次系统更新（安全阀等）
        WaveSystem.Update(dt, playerNode_.position)

        -- Buff 系统更新（动画 + 拾取）
        BuffSystem.Update(dt, playerNode_.position)

        -- HUD 刷新 buff 状态
        UpdateBuffHUD()
    end
end

function HandleTouchBegin(eventType, eventData)
    if gameState_ == STATE_IDLE and not WaveSystem.IsJumpLocked() then
        StartCharging()
    end
end

function HandleTouchEnd(eventType, eventData)
    if gameState_ == STATE_CHARGING then
        ReleaseJump()
    end
end

-- ============================================================================
-- 输入处理
-- ============================================================================

function HandleInput(dt)
    if gameState_ == STATE_IDLE then
        if not WaveSystem.IsJumpLocked() then
            if input:GetMouseButtonPress(MOUSEB_LEFT) or input:GetKeyPress(KEY_SPACE) then
                StartCharging()
            end
        end
        -- WASD 平台上移动
        HandlePlatformMovement(dt)
    elseif gameState_ == STATE_CHARGING then
        if not input:GetMouseButtonDown(MOUSEB_LEFT) and not input:GetKeyDown(KEY_SPACE) then
            ReleaseJump()
        end
    end
end

--- 角色在平台上 WASD 移动（等距视角方向映射）
function HandlePlatformMovement(dt)
    if not isOnGround_ or not playerNode_ then return end

    local moveDir = Vector3(0, 0, 0)
    if input:GetKeyDown(KEY_W) or input:GetKeyDown(KEY_UP) then moveDir = moveDir + DIR_FORWARD end
    if input:GetKeyDown(KEY_S) or input:GetKeyDown(KEY_DOWN) then moveDir = moveDir + DIR_BACK end
    if input:GetKeyDown(KEY_A) or input:GetKeyDown(KEY_LEFT) then moveDir = moveDir + DIR_LEFT end
    if input:GetKeyDown(KEY_D) or input:GetKeyDown(KEY_RIGHT) then moveDir = moveDir + DIR_RIGHT end

    if moveDir:Length() < 0.01 then return end
    moveDir = moveDir:Normalized()

    -- 移速 Buff 加成
    local speedMult = BuffSystem.GetMoveSpeedMult()
    local pos = playerNode_.position
    local newPos = pos + moveDir * Config.PlayerMoveSpeed * speedMult * dt

    -- 限制在当前平台边界内
    local platform = platforms_[currentPlatformIndex_]
    if platform then
        local halfSize = platform.size * 0.5 - Config.PlayerSize * 0.5
        local dx = newPos.x - platform.position.x
        local dz = newPos.z - platform.position.z
        dx = math.max(-halfSize, math.min(halfSize, dx))
        dz = math.max(-halfSize, math.min(halfSize, dz))
        newPos = Vector3(platform.position.x + dx, pos.y, platform.position.z + dz)
    end

    playerNode_.position = newPos
end

-- ============================================================================
-- 跳跃逻辑
-- ============================================================================

function StartCharging()
    -- 再次检查锁定
    if WaveSystem.IsJumpLocked() then return end

    gameState_ = STATE_CHARGING
    chargePower_ = 0

    if currentPlatformIndex_ < #platforms_ then
        local nextPlatform = platforms_[currentPlatformIndex_ + 1]
        local currentPlatform = platforms_[currentPlatformIndex_]
        local dir = nextPlatform.position - currentPlatform.position
        dir.y = 0
        jumpDirection_ = dir:Normalized()
    else
        jumpDirection_ = Vector3(1, 0, 0)
    end

    -- 跳跃时清除非护盾 Buff
    BuffSystem.ClearOnJump()
    -- 移除当前平台上的 Buff 节点
    BuffSystem.RemoveActiveBuff()

    if hintLabel_ then
        hintLabel_:SetVisible(false)
    end
end

function ReleaseJump()
    if gameState_ ~= STATE_CHARGING then return end

    gameState_ = STATE_JUMPING
    isOnGround_ = false

    local power = math.min(chargePower_, Config.JumpMaxPower)
    local horizontalSpeed = power
    local estimatedDistance = horizontalSpeed
    local verticalSpeed = math.min(
        Config.JumpBaseHeight + estimatedDistance * Config.JumpHeightFactor,
        Config.JumpMaxHeight
    )

    playerVelocity_ = Vector3(
        jumpDirection_.x * horizontalSpeed,
        verticalSpeed,
        jumpDirection_.z * horizontalSpeed
    )

    if playerBodyNode_ then
        playerBodyNode_.scale = Vector3(1, 1, 1)
    end

    UpdatePowerBar(0)
end

function UpdateGame(dt)
    if gameState_ == STATE_CHARGING then
        UpdateCharging(dt)
    elseif gameState_ == STATE_JUMPING then
        UpdateJumping(dt)
    elseif gameState_ == STATE_LANDED then
        UpdateLanded(dt)
    end
end

function UpdateCharging(dt)
    chargePower_ = chargePower_ + Config.JumpChargeSpeed * dt
    chargePower_ = math.min(chargePower_, Config.JumpMaxPower)

    local squash = 1.0 - (chargePower_ / Config.JumpMaxPower) * (1.0 - Config.SquashMin)
    if playerBodyNode_ then
        playerBodyNode_.scale = Vector3(1.0 / squash, squash, 1.0 / squash)
    end

    local currentPlatform = platforms_[currentPlatformIndex_]
    if currentPlatform and currentPlatform.node then
        local origScale = currentPlatform.size
        local platformSquash = 1.0 - (chargePower_ / Config.JumpMaxPower) * 0.15
        currentPlatform.node.scale = Vector3(origScale, Config.PlatformHeight * platformSquash, origScale)
    end

    UpdatePowerBar(chargePower_ / Config.JumpMaxPower)
end

function UpdateJumping(dt)
    playerVelocity_.y = playerVelocity_.y + Config.Gravity * dt

    local newPos = playerNode_.position + playerVelocity_ * dt
    playerNode_.position = newPos

    playerBodyNode_:Rotate(Quaternion(360 * dt, Vector3.FORWARD))

    if playerVelocity_.y < 0 then
        local landedPlatform = CheckLanding(newPos)
        if landedPlatform then
            OnLanded(landedPlatform)
            return
        end
    end

    -- 坠落处理
    if newPos.y < Config.FallThreshold then
        OnFallOff()
    end
end

function UpdateLanded(dt)
    landTimer_ = landTimer_ + dt

    if landTimer_ < 0.3 then
        local t = landTimer_ / 0.3
        local bounce = math.sin(t * math.pi) * 0.15
        if playerBodyNode_ then
            playerBodyNode_.scale = Vector3(1.0 + bounce, 1.0 - bounce, 1.0 + bounce)
        end
    else
        if playerBodyNode_ then
            playerBodyNode_.scale = Vector3(1, 1, 1)
        end
        gameState_ = STATE_IDLE
    end
end

function CheckLanding(pos)
    local playerBottom = pos.y - Config.PlayerHeight * 0.5

    for i = currentPlatformIndex_, math.min(currentPlatformIndex_ + 2, #platforms_) do
        local platform = platforms_[i]
        local platTop = platform.position.y + Config.PlatformHeight * 0.5
        local halfSize = platform.size * 0.5

        if math.abs(playerBottom - platTop) < 0.3 then
            local dx = math.abs(pos.x - platform.position.x)
            local dz = math.abs(pos.z - platform.position.z)
            if dx < halfSize and dz < halfSize then
                return i
            end
        end
    end
    return nil
end

function OnLanded(platformIndex)
    gameState_ = STATE_LANDED
    isOnGround_ = true
    playerVelocity_ = Vector3(0, 0, 0)
    landTimer_ = 0

    local platform = platforms_[platformIndex]
    local landY = platform.position.y + Config.PlatformHeight * 0.5 + Config.PlayerHeight * 0.5
    local playerPos = playerNode_.position
    playerNode_.position = Vector3(playerPos.x, landY, playerPos.z)

    playerBodyNode_.rotation = Quaternion()

    -- 着陆判定
    local dx = math.abs(playerPos.x - platform.position.x)
    local dz = math.abs(playerPos.z - platform.position.z)
    local distFromCenter = math.max(dx, dz)
    local isPerfect = (distFromCenter <= Config.PerfectRange)

    -- 恢复上一个平台缩放
    local prevPlatform = platforms_[currentPlatformIndex_]
    if prevPlatform and prevPlatform.node then
        prevPlatform.node.scale = Vector3(prevPlatform.size, Config.PlatformHeight, prevPlatform.size)
    end

    -- 跳到新平台
    if platformIndex > currentPlatformIndex_ then
        currentPlatformIndex_ = platformIndex

        -- 安全兜底：WaveClearJumpLock=true 时理论上不会触发
        if WaveSystem.IsFighting() then
            print("[WARN] OnLanded: wave still fighting after landing, force clearing (should not happen with JumpLock)")
            EnemySystem.ForceKillAll()
            WaveSystem.Reset()
        end

        -- 计分
        if isPerfect then
            combo_ = math.min(combo_ + 1, Config.ComboMax)
            score_ = score_ + 2
        else
            combo_ = 0
            score_ = score_ + 1
        end
        UpdateScoreUI()

        -- 维护平台系统
        MaintainTwoPlatforms()

        -- 在当前平台生成 Buff（玩家落地后才生成，确保可拾取）
        local curPlatform = platforms_[currentPlatformIndex_]
        if curPlatform then
            BuffSystem.SpawnOnPlatform(curPlatform.position, playerHP_, Config.PlayerMaxHP)
        end

        -- 触发新波次（敌人生成）
        if curPlatform then
            WaveSystem.TriggerWave(curPlatform.position)
        end
    end
end

-- ============================================================================
-- HP 系统 & 坠落处理
-- ============================================================================

function OnFallOff()
    playerHP_ = playerHP_ - 1
    UpdateHPUI()
    print(string.format("[HP] Fell off! HP=%d/%d", playerHP_, Config.PlayerMaxHP))

    if playerHP_ <= 0 then
        GameOver()
        return
    end

    -- 复活到当前平台顶部
    local platform = platforms_[currentPlatformIndex_]
    if platform then
        local respawnY = platform.position.y + Config.PlatformHeight * 0.5 + Config.PlayerHeight * 0.5
        playerNode_.position = Vector3(platform.position.x, respawnY, platform.position.z)
    else
        playerNode_.position = Vector3(0, Config.PlatformHeight + Config.PlayerHeight * 0.5, 0)
    end

    playerVelocity_ = Vector3(0, 0, 0)
    playerBodyNode_.rotation = Quaternion()
    playerBodyNode_.scale = Vector3(1, 1, 1)
    isOnGround_ = true
    gameState_ = STATE_IDLE

    invincibleTimer_ = Config.PlayerInvincibleTime
end

--- 玩家被命中回调（优先级：无敌帧 > 护盾 > HP）
function OnPlayerHit(damage)
    -- 1. 无敌帧优先
    if invincibleTimer_ > 0 then return end

    -- 2. 护盾优先（不触发无敌帧）
    if BuffSystem.ConsumeShield() then
        print("[HP] Shield absorbed damage!")
        return
    end

    -- 3. 扣 HP + 触发无敌帧
    playerHP_ = playerHP_ - damage
    UpdateHPUI()
    print(string.format("[HP] Hit! HP=%d/%d", playerHP_, Config.PlayerMaxHP))

    if playerHP_ <= 0 then
        GameOver()
        return
    end

    invincibleTimer_ = Config.PlayerInvincibleTime
end

--- 击杀敌人
function OnEnemyKill()
    score_ = score_ + 3
    UpdateScoreUI()

    -- 通知 WaveSystem 检查清场
    WaveSystem.OnEnemyKilled()
end

-- ============================================================================
-- 波次回调
-- ============================================================================

function OnWaveStart(waveNumber)
    ShowCenterPrompt("WAVE " .. tostring(waveNumber))
    UpdateWaveLabel(waveNumber)
end

function OnWaveCleared(waveNumber)
    ShowCenterPrompt("CLEAR!")
    -- 额外加分
    score_ = score_ + 5
    UpdateScoreUI()
    print(string.format("[WAVE] Wave %d cleared! Bonus +5, total=%d", waveNumber, score_))
end

-- ============================================================================
-- Buff 回调
-- ============================================================================

function OnBuffPickup(buffId, buffName)
    print(string.format("[BUFF] Picked up: %s", buffName))
end

function OnBuffClear()
    print("[BUFF] Non-shield buffs cleared")
end

function OnHeal(amount)
    playerHP_ = math.min(playerHP_ + amount, Config.PlayerMaxHP)
    UpdateHPUI()
    print(string.format("[BUFF] Healed +%d, HP=%d/%d", amount, playerHP_, Config.PlayerMaxHP))
end

function OnShieldBreak()
    print("[BUFF] Shield broke!")
    UpdateBuffHUD()
end

-- ============================================================================
-- Game Over / Restart
-- ============================================================================

function GameOver()
    gameState_ = STATE_GAMEOVER

    if score_ > bestScore_ then
        bestScore_ = score_
    end

    if gameOverPanel_ then
        gameOverPanel_:SetVisible(true)
    end
    if finalScoreLabel_ then
        finalScoreLabel_:SetText(tostring(score_))
    end
    if bestScoreLabel_ then
        bestScoreLabel_:SetText("最高: " .. tostring(bestScore_))
    end
end

function RestartGame()
    if gameOverPanel_ then
        gameOverPanel_:SetVisible(false)
    end

    -- 清除平台
    for _, p in ipairs(platforms_) do
        if p.node then p.node:Remove() end
    end
    platforms_ = {}
    currentPlatformIndex_ = 1

    -- 重置状态
    score_ = 0
    combo_ = 0
    playerHP_ = Config.PlayerMaxHP
    invincibleTimer_ = 0
    UpdateScoreUI()
    UpdateHPUI()

    -- 重置玩家
    playerNode_.position = Vector3(0, Config.PlatformHeight + Config.PlayerHeight * 0.5, 0)
    playerBodyNode_.scale = Vector3(1, 1, 1)
    playerBodyNode_.rotation = Quaternion()
    playerBodyNode_:SetEnabled(true)
    playerVelocity_ = Vector3(0, 0, 0)
    isOnGround_ = true

    -- 重新生成平台
    GenerateInitialPlatforms()
    cameraTarget_ = Vector3(0, 0, 0)
    gameState_ = STATE_IDLE

    -- 清除子系统
    EnemySystem.Clear()
    CombatSystem.Clear()
    WaveSystem.Reset()
    BuffSystem.Reset()

    -- UI 重置
    if waveLabel_ then waveLabel_:SetText("") end
    if centerPrompt_ then centerPrompt_:SetText("") end
    if buffLabel_ then buffLabel_:SetText("") end
    if shieldIcon_ then shieldIcon_:SetText("") end
    if hintLabel_ then hintLabel_:SetVisible(true) end
end

-- ============================================================================
-- 相机
-- ============================================================================

function UpdateCamera(dt)
    if not playerNode_ or not cameraNode_ then return end

    local targetPos
    if currentPlatformIndex_ <= #platforms_ then
        local currentPlatform = platforms_[currentPlatformIndex_]
        if currentPlatformIndex_ < #platforms_ then
            local nextPlatform = platforms_[currentPlatformIndex_ + 1]
            targetPos = (currentPlatform.position + nextPlatform.position) * 0.5
        else
            targetPos = currentPlatform.position
        end
    else
        targetPos = playerNode_.position
    end

    local smoothFactor = math.min(1.0, dt * Config.CameraSmooth)
    local diff = targetPos - cameraTarget_
    cameraTarget_ = Vector3(
        cameraTarget_.x + diff.x * smoothFactor,
        cameraTarget_.y + diff.y * smoothFactor,
        cameraTarget_.z + diff.z * smoothFactor
    )

    local camPos = cameraTarget_ + Vector3(-Config.CameraDistance * 0.35, Config.CameraHeight, -Config.CameraDistance * 0.35)
    cameraNode_.position = camPos
    cameraNode_:LookAt(cameraTarget_ + Vector3(0, 0.5, 0))
end

-- ============================================================================
-- UI 更新
-- ============================================================================

function UpdateScoreUI()
    if scoreLabel_ then
        scoreLabel_:SetText(tostring(score_))
    end
end

function UpdateHPUI()
    if hpLabel_ then
        hpLabel_:SetText(GetHPText())
    end
end

function UpdateWaveLabel(waveNumber)
    if waveLabel_ then
        waveLabel_:SetText("Wave " .. tostring(waveNumber))
    end
end

function UpdateBuffHUD()
    -- 护盾图标
    if shieldIcon_ then
        if BuffSystem.HasShield() then
            shieldIcon_:SetText("🛡 护盾")
        else
            shieldIcon_:SetText("")
        end
    end

    -- 激活的 Buff 列表
    if buffLabel_ then
        local parts = {}
        if BuffSystem.GetAttackSpeedMult() < 1.0 then
            table.insert(parts, "攻速↑")
        end
        if BuffSystem.GetDamageMult() > 1.0 then
            table.insert(parts, "伤害↑")
        end
        if BuffSystem.GetMoveSpeedMult() > 1.0 then
            table.insert(parts, "移速↑")
        end
        buffLabel_:SetText(table.concat(parts, " "))
    end
end

function UpdatePowerBar(ratio)
    if powerBar_ then
        local fill = powerBar_:FindById("powerFill")
        if fill then
            fill:SetStyle({ width = tostring(math.floor(ratio * 100)) .. "%" })
        end
    end
end

-- ============================================================================
-- 中央提示动画
-- ============================================================================

function ShowCenterPrompt(text)
    promptText_ = text
    promptTimer_ = 2.0  -- 显示 2 秒
    if centerPrompt_ then
        centerPrompt_:SetText(text)
        centerPrompt_:SetStyle({ fontColor = { 255, 255, 255, 255 } })
    end
end

function UpdatePrompt(dt)
    if promptTimer_ <= 0 then return end

    promptTimer_ = promptTimer_ - dt

    if promptTimer_ <= 0 then
        -- 淡出完成
        if centerPrompt_ then
            centerPrompt_:SetText("")
            centerPrompt_:SetStyle({ fontColor = { 255, 255, 255, 0 } })
        end
    elseif promptTimer_ < 0.5 then
        -- 淡出
        local alpha = math.floor((promptTimer_ / 0.5) * 255)
        if centerPrompt_ then
            centerPrompt_:SetStyle({ fontColor = { 255, 255, 255, alpha } })
        end
    end
end
