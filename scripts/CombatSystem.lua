-- ============================================================================
-- CombatSystem.lua - 战斗系统
-- 管理玩家子弹和敌人子弹，碰撞检测
-- 接入 Buff 系统（伤害倍率、攻速倍率、护盾优先级）
-- ============================================================================

local Config = require("Config")
local EnemySystem = require("EnemySystem")
local BuffSystem = require("BuffSystem")

local CombatSystem = {}

-- 内部状态
local playerBullets_ = {}   -- 玩家子弹列表
local enemyBullets_ = {}    -- 敌人子弹列表
local fireTimer_ = 0        -- 玩家射击计时器
local canShoot_ = true      -- 是否可以射击（着地时才能射击）
---@type Scene|nil
local scene_ = nil

-- 共享材质
---@type Material|nil
local playerBulletMat_ = nil
---@type Material|nil
local enemyBulletMat_ = nil

-- 回调
local onPlayerHit_ = nil    -- 玩家被击中回调(damage)
local onEnemyKill_ = nil    -- 击杀敌人回调

-- ============================================================================
-- 初始化
-- ============================================================================

function CombatSystem.Init(scene, callbacks)
    scene_ = scene
    playerBullets_ = {}
    enemyBullets_ = {}
    fireTimer_ = 0
    canShoot_ = true

    onPlayerHit_ = callbacks and callbacks.onPlayerHit or nil
    onEnemyKill_ = callbacks and callbacks.onEnemyKill or nil

    -- 玩家子弹材质（亮黄色发光感）
    playerBulletMat_ = Material:new()
    playerBulletMat_:SetTechnique(0, cache:GetResource("Technique", "Techniques/PBR/PBRNoTexture.xml"))
    playerBulletMat_:SetShaderParameter("MatDiffColor", Variant(Color(1.0, 0.9, 0.2, 1.0)))
    playerBulletMat_:SetShaderParameter("MatEmissiveColor", Variant(Color(2.0, 1.8, 0.4, 1.0)))
    playerBulletMat_:SetShaderParameter("Metallic", Variant(0.8))
    playerBulletMat_:SetShaderParameter("Roughness", Variant(0.2))

    -- 敌人子弹材质（紫红色）
    enemyBulletMat_ = Material:new()
    enemyBulletMat_:SetTechnique(0, cache:GetResource("Technique", "Techniques/PBR/PBRNoTexture.xml"))
    enemyBulletMat_:SetShaderParameter("MatDiffColor", Variant(Color(0.9, 0.1, 0.6, 1.0)))
    enemyBulletMat_:SetShaderParameter("MatEmissiveColor", Variant(Color(1.8, 0.2, 1.2, 1.0)))
    enemyBulletMat_:SetShaderParameter("Metallic", Variant(0.8))
    enemyBulletMat_:SetShaderParameter("Roughness", Variant(0.2))

    print("[CombatSystem] Initialized")
end

-- ============================================================================
-- 设置射击状态
-- ============================================================================

function CombatSystem.SetCanShoot(canShoot)
    canShoot_ = canShoot
end

-- ============================================================================
-- 更新
-- ============================================================================

---@param dt number
---@param playerPos Vector3
function CombatSystem.Update(dt, playerPos)
    -- 获取 Buff 加成
    local attackSpeedMult = BuffSystem.GetAttackSpeedMult()
    local damageMult = BuffSystem.GetDamageMult()

    -- 玩家自动射击（着地时），攻速受 Buff 影响
    if canShoot_ then
        fireTimer_ = fireTimer_ + dt
        local effectiveFireRate = Config.BulletFireRate * attackSpeedMult
        if fireTimer_ >= effectiveFireRate then
            fireTimer_ = 0
            FirePlayerBullet(playerPos, damageMult)
        end
    else
        fireTimer_ = 0
    end

    -- 敌人射击
    local shooters = EnemySystem.GetReadyToShoot()
    for _, enemy in ipairs(shooters) do
        FireEnemyBullet(enemy, playerPos)
    end

    -- 更新子弹
    UpdatePlayerBullets(dt)
    UpdateEnemyBullets(dt, playerPos)
end

-- ============================================================================
-- 玩家射击
-- ============================================================================

function FirePlayerBullet(playerPos, damageMult)
    -- 锁定最近的敌人
    local enemies = EnemySystem.GetEnemies()
    local nearestEnemy = nil
    local nearestDist = math.huge
    for _, enemy in ipairs(enemies) do
        if enemy.alive then
            local dist = (enemy.node.position - playerPos):Length()
            if dist < nearestDist then
                nearestDist = dist
                nearestEnemy = enemy
            end
        end
    end

    -- 没有敌人时不射击
    if not nearestEnemy then return end

    local node = scene_:CreateChild("PlayerBullet")
    node.position = Vector3(playerPos.x, playerPos.y + Config.PlayerHeight * 0.5, playerPos.z)
    node.scale = Vector3(Config.BulletSize * 2, Config.BulletSize * 2, Config.BulletSize * 2)

    local model = node:CreateComponent("StaticModel")
    model:SetModel(cache:GetResource("Model", "Models/Sphere.mdl"))
    model:SetMaterial(playerBulletMat_)

    -- 锁定敌人方向
    local targetPos = nearestEnemy.node.position
    local bulletDir = (targetPos - node.position):Normalized()

    local bullet = {
        node = node,
        velocity = bulletDir * Config.BulletSpeed,
        lifetime = Config.BulletLifetime,
        damage = Config.BulletDamage * damageMult,
    }
    table.insert(playerBullets_, bullet)
end

-- ============================================================================
-- 敌人射击（使用波次配置的子弹速度）
-- ============================================================================

function FireEnemyBullet(enemy, playerPos)
    local enemyPos = enemy.node.position
    local node = scene_:CreateChild("EnemyBullet")
    node.position = Vector3(enemyPos.x, enemyPos.y, enemyPos.z)
    node.scale = Vector3(Config.EnemyBulletSize * 2, Config.EnemyBulletSize * 2, Config.EnemyBulletSize * 2)

    local model = node:CreateComponent("StaticModel")
    model:SetModel(cache:GetResource("Model", "Models/Sphere.mdl"))
    model:SetMaterial(enemyBulletMat_)

    -- 使用敌人自身的子弹速度（波次配置）
    local bulletSpeed = enemy.bulletSpeed or Config.EnemyBulletSpeed

    -- 敌人子弹：向玩家大致方向发射，带随机偏移形成弹幕
    local baseDir = (playerPos - enemyPos):Normalized()

    -- 随机角度偏移（绕Y轴旋转 -30° ~ +30°）
    local angleOffset = (math.random() - 0.5) * 60  -- 度
    local rad = math.rad(angleOffset)
    local cosA = math.cos(rad)
    local sinA = math.sin(rad)
    local finalDir = Vector3(
        baseDir.x * cosA - baseDir.z * sinA,
        baseDir.y * 0.5,  -- 略微下倾
        baseDir.x * sinA + baseDir.z * cosA
    ):Normalized()

    local bullet = {
        node = node,
        velocity = finalDir * bulletSpeed,
        lifetime = 4.0,
        damage = Config.EnemyBulletDamage,
    }
    table.insert(enemyBullets_, bullet)
end

-- ============================================================================
-- 子弹更新 & 碰撞检测
-- ============================================================================

function UpdatePlayerBullets(dt)
    local enemies = EnemySystem.GetEnemies()

    for i = #playerBullets_, 1, -1 do
        local bullet = playerBullets_[i]
        bullet.lifetime = bullet.lifetime - dt

        if bullet.lifetime <= 0 then
            bullet.node:Remove()
            table.remove(playerBullets_, i)
        else
            local pos = bullet.node.position
            local newPos = pos + bullet.velocity * dt
            bullet.node.position = newPos

            -- 碰撞检测：玩家子弹 vs 敌人
            local hit = false
            for _, enemy in ipairs(enemies) do
                if enemy.alive then
                    local enemyPos = enemy.node.position
                    local dist = (newPos - enemyPos):Length()
                    local hitRadius = Config.BulletSize + Config.EnemySize * 0.5
                    if dist < hitRadius then
                        local killed = EnemySystem.DamageEnemy(enemy, bullet.damage)
                        if killed and onEnemyKill_ then
                            onEnemyKill_()
                        end
                        bullet.node:Remove()
                        table.remove(playerBullets_, i)
                        hit = true
                        break
                    end
                end
            end
        end
    end
end

function UpdateEnemyBullets(dt, playerPos)
    for i = #enemyBullets_, 1, -1 do
        local bullet = enemyBullets_[i]
        bullet.lifetime = bullet.lifetime - dt

        if bullet.lifetime <= 0 then
            bullet.node:Remove()
            table.remove(enemyBullets_, i)
        else
            local pos = bullet.node.position
            local newPos = pos + bullet.velocity * dt
            bullet.node.position = newPos

            -- 碰撞检测：敌人子弹 vs 玩家
            local dist = (newPos - playerPos):Length()
            local hitRadius = Config.EnemyBulletSize + Config.PlayerSize * 0.5
            if dist < hitRadius then
                -- 命中玩家 → 通知回调（main 里处理护盾/无敌帧优先级）
                if onPlayerHit_ then
                    onPlayerHit_(bullet.damage)
                end
                bullet.node:Remove()
                table.remove(enemyBullets_, i)
            else
                if dist > 12.0 then
                    bullet.node:Remove()
                    table.remove(enemyBullets_, i)
                end
            end
        end
    end
end

-- ============================================================================
-- 清除
-- ============================================================================

function CombatSystem.Clear()
    for _, b in ipairs(playerBullets_) do
        if b.node then b.node:Remove() end
    end
    for _, b in ipairs(enemyBullets_) do
        if b.node then b.node:Remove() end
    end
    playerBullets_ = {}
    enemyBullets_ = {}
    fireTimer_ = 0
    print("[CombatSystem] Cleared all bullets")
end

return CombatSystem
