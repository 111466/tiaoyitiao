-- ============================================================================
-- WaveSystem.lua - 波次系统
-- 管理波次状态机（idle → delay → fighting → cleared）
-- 跳跃锁定、安全阀机制
-- ============================================================================

local Config = require("Config")
local EnemySystem = require("EnemySystem")

local WaveSystem = {}

-- 波次状态
local WAVE_IDLE = "idle"           -- 等待（初始/跳跃中）
local WAVE_DELAY = "delay"         -- 着陆延迟（等待生成敌人）
local WAVE_FIGHTING = "fighting"   -- 战斗中
local WAVE_CLEARED = "cleared"     -- 已清除，可以跳跃

-- 内部状态
local waveState_ = WAVE_IDLE
local waveNumber_ = 0              -- 当前波次编号
local waveTimer_ = 0               -- 通用计时器（delay计时 / 战斗计时）
local lastEnemyTimer_ = 0          -- 最后一敌存活计时（流血用）
local jumpLocked_ = false          -- 跳跃锁定状态
---@type Vector3
local currentPlatformPos_ = Vector3(0, 0, 0)

-- 回调
local onWaveStart_ = nil           -- 波次开始回调(waveNumber)
local onWaveCleared_ = nil         -- 波次清除回调(waveNumber)
local onEnemyKilled_ = nil         -- 敌人被击杀回调

-- ============================================================================
-- 初始化
-- ============================================================================

---@param callbacks table {onWaveStart, onWaveCleared, onEnemyKilled}
function WaveSystem.Init(callbacks)
    waveState_ = WAVE_IDLE
    waveNumber_ = 0
    waveTimer_ = 0
    lastEnemyTimer_ = 0
    jumpLocked_ = false

    onWaveStart_ = callbacks and callbacks.onWaveStart or nil
    onWaveCleared_ = callbacks and callbacks.onWaveCleared or nil
    onEnemyKilled_ = callbacks and callbacks.onEnemyKilled or nil

    print("[WaveSystem] Initialized")
end

-- ============================================================================
-- 触发新波次（玩家着陆时由 main 调用）
-- ============================================================================

---@param platformPos Vector3 当前平台位置
function WaveSystem.TriggerWave(platformPos)
    waveNumber_ = waveNumber_ + 1
    waveState_ = WAVE_DELAY
    waveTimer_ = 0
    lastEnemyTimer_ = 0
    currentPlatformPos_ = platformPos

    -- 锁定跳跃
    if Config.WaveClearJumpLock then
        jumpLocked_ = true
    end

    print(string.format("[WaveSystem] Wave %d triggered, delay %.1fs", waveNumber_, Config.WaveStartDelay))

    -- 通知回调（显示 Wave N 提示）
    if onWaveStart_ then
        onWaveStart_(waveNumber_)
    end
end

-- ============================================================================
-- 内部：延迟阶段
-- ============================================================================

function WaveSystem._UpdateDelay(dt)
    waveTimer_ = waveTimer_ + dt
    if waveTimer_ >= Config.WaveStartDelay then
        -- 延迟结束，生成敌人
        EnemySystem.SpawnWave(waveNumber_, currentPlatformPos_)
        waveState_ = WAVE_FIGHTING
        waveTimer_ = 0
        lastEnemyTimer_ = 0
        print(string.format("[WaveSystem] Wave %d FIGHTING!", waveNumber_))
    end
end

-- ============================================================================
-- 内部：战斗阶段
-- ============================================================================

function WaveSystem._UpdateFighting(dt, playerPos)
    waveTimer_ = waveTimer_ + dt

    local aliveCount = EnemySystem.GetAliveCount()

    -- 检查清场
    if aliveCount == 0 then
        WaveSystem._OnCleared()
        return
    end

    -- === 安全阀 ===

    -- 1. 总时长超时 → 强制清场
    if waveTimer_ >= Config.WaveSafetyTimeout then
        print(string.format("[WaveSystem] Safety valve: timeout %.0fs, force clear", waveTimer_))
        EnemySystem.ForceKillAll()
        WaveSystem._OnCleared()
        return
    end

    -- 2. 异常敌人 → 强制移向玩家
    EnemySystem.ForceEnemyTowardPlayer(playerPos)

    -- 3. 最后一敌流血
    if aliveCount == 1 then
        lastEnemyTimer_ = lastEnemyTimer_ + dt
        if lastEnemyTimer_ >= Config.LastEnemyBleedTime then
            local killed = EnemySystem.ApplyBleedToLast(Config.LastEnemyBleedDPS, dt)
            if killed then
                if onEnemyKilled_ then onEnemyKilled_() end
                WaveSystem._OnCleared()
                return
            end
        end
    else
        lastEnemyTimer_ = 0
    end
end

-- ============================================================================
-- 更新（每帧调用）
-- ============================================================================

function WaveSystem.Update(dt, playerPos)
    if waveState_ == WAVE_DELAY then
        WaveSystem._UpdateDelay(dt)
    elseif waveState_ == WAVE_FIGHTING then
        WaveSystem._UpdateFighting(dt, playerPos)
    end
end

-- ============================================================================
-- 内部：波次清除
-- ============================================================================

function WaveSystem._OnCleared()
    waveState_ = WAVE_CLEARED
    jumpLocked_ = false

    print(string.format("[WaveSystem] Wave %d CLEARED!", waveNumber_))

    if onWaveCleared_ then
        onWaveCleared_(waveNumber_)
    end
end

-- ============================================================================
-- 通知：敌人被击杀（由 CombatSystem 调用）
-- ============================================================================

function WaveSystem.OnEnemyKilled()
    if onEnemyKilled_ then
        onEnemyKilled_()
    end

    -- 检查是否全部消灭
    if waveState_ == WAVE_FIGHTING then
        local aliveCount = EnemySystem.GetAliveCount()
        if aliveCount == 0 then
            WaveSystem._OnCleared()
        end
    end
end

-- ============================================================================
-- 查询接口
-- ============================================================================

function WaveSystem.IsJumpLocked()
    return jumpLocked_
end

function WaveSystem.GetState()
    return waveState_
end

function WaveSystem.GetWaveNumber()
    return waveNumber_
end

function WaveSystem.IsFighting()
    return waveState_ == WAVE_FIGHTING
end

function WaveSystem.IsCleared()
    return waveState_ == WAVE_CLEARED
end

-- ============================================================================
-- 重置（游戏重新开始时）
-- ============================================================================

function WaveSystem.Reset()
    waveState_ = WAVE_IDLE
    waveNumber_ = 0
    waveTimer_ = 0
    lastEnemyTimer_ = 0
    jumpLocked_ = false
    print("[WaveSystem] Reset")
end

return WaveSystem
