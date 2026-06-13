-- ============================================================================
-- BuffSystem.lua - Buff 系统
-- 管理 Buff 生成、拾取、效果应用、跳跃时清除
-- ============================================================================

local Config = require("Config")

local BuffSystem = {}

-- Buff 类型定义
local BUFF_ATTACK_SPEED = 1  -- 攻速提升
local BUFF_DAMAGE = 2        -- 伤害加倍
local BUFF_HEAL = 3          -- 生命恢复
local BUFF_MOVE_SPEED = 4    -- 移速提升
local BUFF_SHIELD = 5        -- 护盾

-- 内部状态
---@type Scene|nil
local scene_ = nil
local activeBuff_ = nil      -- 当前平台上的 Buff {id, node, collected}
local totalTime_ = 0         -- 全局时间（动画用）

-- 玩家 Buff 效果
local playerBuffs_ = {
    attackSpeedMult = 1.0,
    damageMult = 1.0,
    moveSpeedMult = 1.0,
    shield = false,
}

-- 共享材质缓存 (buffId -> Material)
local buffMaterials_ = {}

-- 回调
local onBuffPickup_ = nil     -- 拾取回调(buffId, buffName)
local onBuffClear_ = nil      -- 清除回调
local onHeal_ = nil           -- 回血回调(amount)
local onShieldBreak_ = nil    -- 护盾消耗回调

-- ============================================================================
-- 初始化
-- ============================================================================

---@param scene Scene
---@param callbacks table {onBuffPickup, onBuffClear, onHeal, onShieldBreak}
function BuffSystem.Init(scene, callbacks)
    scene_ = scene
    activeBuff_ = nil
    totalTime_ = 0
    ResetBuffEffects()

    onBuffPickup_ = callbacks and callbacks.onBuffPickup or nil
    onBuffClear_ = callbacks and callbacks.onBuffClear or nil
    onHeal_ = callbacks and callbacks.onHeal or nil
    onShieldBreak_ = callbacks and callbacks.onShieldBreak or nil

    -- 预创建 Buff 材质
    for i = 1, Config.BuffTypes do
        local mat = Material:new()
        mat:SetTechnique(0, cache:GetResource("Technique", "Techniques/PBR/PBRNoTexture.xml"))
        local color = Config.BuffColors[i]
        mat:SetShaderParameter("MatDiffColor", Variant(color))
        mat:SetShaderParameter("MatEmissiveColor", Variant(Color(color.r * 2, color.g * 2, color.b * 2, 1.0)))
        mat:SetShaderParameter("Metallic", Variant(0.6))
        mat:SetShaderParameter("Roughness", Variant(0.3))
        buffMaterials_[i] = mat
    end

    print("[BuffSystem] Initialized")
end

-- ============================================================================
-- 在平台上生成 Buff
-- ============================================================================

---@param platformPos Vector3 平台位置
---@param playerHP number 当前玩家HP（用于保底机制）
---@param maxHP number 最大HP
function BuffSystem.SpawnOnPlatform(platformPos, playerHP, maxHP)
    -- 清除旧的（如果有）
    BuffSystem.RemoveActiveBuff()

    -- 根据HP决定Buff类型（保底机制）
    local buffId = RollBuffId(playerHP, maxHP)

    -- 创建节点
    local node = scene_:CreateChild("Buff")
    node.position = Vector3(
        platformPos.x,
        platformPos.y + Config.PlatformHeight * 0.5 + Config.BuffFloatHeight,
        platformPos.z
    )
    node.scale = Vector3(Config.BuffRadius * 2, Config.BuffRadius * 2, Config.BuffRadius * 2)

    local model = node:CreateComponent("StaticModel")
    model:SetModel(cache:GetResource("Model", "Models/Sphere.mdl"))
    model:SetMaterial(buffMaterials_[buffId])
    model.castShadows = false

    activeBuff_ = {
        id = buffId,
        node = node,
        collected = false,
        baseY = node.position.y,
    }

    print(string.format("[BuffSystem] Spawned buff '%s' on platform", Config.BuffNames[buffId]))
end

-- ============================================================================
-- Buff 随机（带保底权重）
-- ============================================================================

function RollBuffId(playerHP, maxHP)
    local hpRatio = playerHP / maxHP

    if hpRatio <= Config.BuffHealBoostThreshold_Low then
        -- HP <= 40%: 回血权重大幅提升
        local weights = {1, 1, 4, 1, 2}
        return WeightedRandom(weights)
    elseif hpRatio <= Config.BuffHealBoostThreshold_Mid then
        -- HP <= 60%: 略微倾斜
        local weights = {2, 2, 3, 2, 2}
        return WeightedRandom(weights)
    else
        -- HP 健康: 等概率
        return math.random(1, Config.BuffTypes)
    end
end

function WeightedRandom(weights)
    local total = 0
    for _, w in ipairs(weights) do
        total = total + w
    end
    local r = math.random() * total
    local acc = 0
    for i, w in ipairs(weights) do
        acc = acc + w
        if r <= acc then
            return i
        end
    end
    return #weights
end

-- ============================================================================
-- 更新（动画 + 拾取检测）
-- ============================================================================

---@param dt number
---@param playerPos Vector3
function BuffSystem.Update(dt, playerPos)
    totalTime_ = totalTime_ + dt

    if not activeBuff_ or activeBuff_.collected then return end

    local node = activeBuff_.node
    if not node then return end

    -- 旋转动画
    node:Rotate(Quaternion(Config.BuffRotateSpeed * dt, Vector3.UP))

    -- 上下浮动
    local bobOffset = math.sin(totalTime_ * Config.BuffBobSpeed * math.pi * 2) * Config.BuffBobAmplitude
    local pos = node.position
    node.position = Vector3(pos.x, activeBuff_.baseY + bobOffset, pos.z)

    -- 拾取判定
    local dist = (playerPos - node.position):Length()
    if dist < Config.BuffPickupRange then
        PickupBuff()
    end
end

-- ============================================================================
-- 拾取 Buff
-- ============================================================================

function PickupBuff()
    if not activeBuff_ or activeBuff_.collected then return end

    activeBuff_.collected = true
    local buffId = activeBuff_.id

    -- 应用效果
    ApplyBuffEffect(buffId)

    -- 移除节点
    if activeBuff_.node then
        activeBuff_.node:Remove()
        activeBuff_.node = nil
    end

    -- 通知回调
    if onBuffPickup_ then
        onBuffPickup_(buffId, Config.BuffNames[buffId])
    end

    print(string.format("[BuffSystem] Picked up: %s", Config.BuffNames[buffId]))
end

-- ============================================================================
-- 应用 Buff 效果
-- ============================================================================

function ApplyBuffEffect(buffId)
    if buffId == BUFF_ATTACK_SPEED then
        playerBuffs_.attackSpeedMult = 0.5  -- 射击间隔减半 = 攻速翻倍
    elseif buffId == BUFF_DAMAGE then
        playerBuffs_.damageMult = 2.0
    elseif buffId == BUFF_HEAL then
        -- 即时效果：通知 main 回血
        if onHeal_ then
            onHeal_(1)
        end
    elseif buffId == BUFF_MOVE_SPEED then
        playerBuffs_.moveSpeedMult = 1.5
    elseif buffId == BUFF_SHIELD then
        playerBuffs_.shield = true
    end
end

-- ============================================================================
-- 跳跃时清除（非护盾 Buff）
-- ============================================================================

function BuffSystem.ClearOnJump()
    local hadBuffs = (playerBuffs_.attackSpeedMult ~= 1.0 or
                      playerBuffs_.damageMult ~= 1.0 or
                      playerBuffs_.moveSpeedMult ~= 1.0)

    playerBuffs_.attackSpeedMult = 1.0
    playerBuffs_.damageMult = 1.0
    playerBuffs_.moveSpeedMult = 1.0
    -- 注意: shield 不清除

    if hadBuffs and onBuffClear_ then
        onBuffClear_()
    end

    print("[BuffSystem] Cleared non-shield buffs on jump")
end

-- ============================================================================
-- 护盾消耗（被命中时调用）
-- ============================================================================

---@return boolean 是否有护盾抵挡了伤害
function BuffSystem.ConsumeShield()
    if playerBuffs_.shield then
        playerBuffs_.shield = false
        if onShieldBreak_ then
            onShieldBreak_()
        end
        print("[BuffSystem] Shield consumed!")
        return true
    end
    return false
end

-- ============================================================================
-- 查询接口
-- ============================================================================

function BuffSystem.GetPlayerBuffs()
    return playerBuffs_
end

function BuffSystem.GetAttackSpeedMult()
    return playerBuffs_.attackSpeedMult
end

function BuffSystem.GetDamageMult()
    return playerBuffs_.damageMult
end

function BuffSystem.GetMoveSpeedMult()
    return playerBuffs_.moveSpeedMult
end

function BuffSystem.HasShield()
    return playerBuffs_.shield
end

function BuffSystem.GetActiveBuffId()
    if activeBuff_ and not activeBuff_.collected then
        return activeBuff_.id
    end
    return nil
end

-- ============================================================================
-- 移除当前平台上的 Buff 节点
-- ============================================================================

function BuffSystem.RemoveActiveBuff()
    if activeBuff_ and activeBuff_.node then
        activeBuff_.node:Remove()
    end
    activeBuff_ = nil
end

-- ============================================================================
-- 重置（游戏重新开始）
-- ============================================================================

function ResetBuffEffects()
    playerBuffs_.attackSpeedMult = 1.0
    playerBuffs_.damageMult = 1.0
    playerBuffs_.moveSpeedMult = 1.0
    playerBuffs_.shield = false
end

function BuffSystem.Reset()
    BuffSystem.RemoveActiveBuff()
    ResetBuffEffects()
    totalTime_ = 0
    print("[BuffSystem] Reset")
end

return BuffSystem
