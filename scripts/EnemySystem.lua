-- ============================================================================
-- EnemySystem.lua - 敌人系统（波次驱动）
-- 敌人生成由 WaveSystem 触发，不再自动定时生成
-- 敌人锚定在当前平台上方区域，左右巡逻移动
-- ============================================================================

local Config = require("Config")

local EnemySystem = {}

-- 内部状态
local enemies_ = {}         -- 活跃敌人列表
---@type Scene|nil
local scene_ = nil
---@type Vector3
local anchorPosition_ = Vector3(0, 0, 0)  -- 敌人活动锚点（平台位置）

-- 敌人材质（共享）
---@type Material|nil
local enemyMat_ = nil
---@type Material|nil
local enemyHitMat_ = nil

-- ============================================================================
-- 初始化
-- ============================================================================

function EnemySystem.Init(scene)
    scene_ = scene
    enemies_ = {}

    -- 创建共享材质 - 敌人正常（红色）
    enemyMat_ = Material:new()
    enemyMat_:SetTechnique(0, cache:GetResource("Technique", "Techniques/PBR/PBRNoTexture.xml"))
    enemyMat_:SetShaderParameter("MatDiffColor", Variant(Color(0.9, 0.2, 0.2, 1.0)))
    enemyMat_:SetShaderParameter("Metallic", Variant(0.3))
    enemyMat_:SetShaderParameter("Roughness", Variant(0.5))

    -- 受击闪白材质
    enemyHitMat_ = Material:new()
    enemyHitMat_:SetTechnique(0, cache:GetResource("Technique", "Techniques/PBR/PBRNoTexture.xml"))
    enemyHitMat_:SetShaderParameter("MatDiffColor", Variant(Color(1.0, 1.0, 1.0, 1.0)))
    enemyHitMat_:SetShaderParameter("Metallic", Variant(0.0))
    enemyHitMat_:SetShaderParameter("Roughness", Variant(0.3))

    print("[EnemySystem] Initialized")
end

-- ============================================================================
-- 设置敌人活动锚点（当前平台位置）
-- ============================================================================

function EnemySystem.SetAnchorPosition(pos)
    anchorPosition_ = pos
end

-- ============================================================================
-- 波次生成：根据波次编号生成一批敌人
-- ============================================================================

---@param waveNumber number 波次编号(从1开始)
---@param platformPos Vector3 当前平台位置
---@return number 生成的敌人数量
function EnemySystem.SpawnWave(waveNumber, platformPos)
    -- 按公式计算敌人数量
    local count = math.min(
        Config.WaveEnemyBase + math.floor(waveNumber * Config.WaveEnemyGrowth),
        Config.WaveEnemyMax
    )

    -- 按波次计算敌人属性
    local enemyHP = 1 + math.floor(waveNumber / 3)
    local shootInterval = math.max(2.5 - waveNumber * 0.1, 1.0)
    local bulletSpeed = math.min(4.0 + waveNumber * 0.3, 8.0)
    local moveSpeed = math.min(1.5 + waveNumber * 0.1, 3.0)

    anchorPosition_ = platformPos

    for i = 1, count do
        EnemySystem._SpawnEnemy(platformPos, i, count, {
            hp = enemyHP,
            shootInterval = shootInterval,
            bulletSpeed = bulletSpeed,
            moveSpeed = moveSpeed,
        })
    end

    print(string.format("[EnemySystem] Wave %d: spawned %d enemies (HP=%d, shootInterval=%.1fs)",
        waveNumber, count, enemyHP, shootInterval))
    return count
end

-- ============================================================================
-- 内部：生成单个敌人
-- ============================================================================

---@param platformPos Vector3
---@param index number 第几个敌人
---@param total number 总数
---@param stats table {hp, shootInterval, bulletSpeed, moveSpeed}
function EnemySystem._SpawnEnemy(platformPos, index, total, stats)
    local node = scene_:CreateChild("Enemy")

    -- 敌人生成位置：在平台的屏幕下方（等距视角中 +X,+Z 方向为近处/屏幕底部）
    -- 沿弧形分布在平台前方（朝向相机一侧），让玩家有足够反应时间
    local arcSpread = math.pi * 0.6  -- 60%弧度的扇形分布
    local baseAngle = math.pi * 0.25  -- 朝向屏幕底部的基准角度（+X,+Z方向）
    local spreadAngle = baseAngle - arcSpread * 0.5 + (index / (total + 1)) * arcSpread
    local spreadDist = Config.EnemySpawnRadius + math.random() * 0.5

    local offsetX = math.cos(spreadAngle) * spreadDist
    local offsetZ = math.sin(spreadAngle) * spreadDist

    local spawnPos = Vector3(
        platformPos.x + offsetX,
        platformPos.y + Config.EnemyYOffset,
        platformPos.z + offsetZ
    )
    node.position = spawnPos

    -- 敌人模型：球体
    local model = node:CreateComponent("StaticModel")
    model:SetModel(cache:GetResource("Model", "Models/Sphere.mdl"))
    node.scale = Vector3(Config.EnemySize, Config.EnemySize, Config.EnemySize)
    model:SetMaterial(enemyMat_)
    model.castShadows = true

    -- 敌人数据
    local enemy = {
        node = node,
        model = model,
        hp = stats.hp,
        maxHP = stats.hp,
        moveSpeed = stats.moveSpeed,
        shootInterval = stats.shootInterval,
        bulletSpeed = stats.bulletSpeed,
        moveDir = math.random() > 0.5 and 1 or -1,
        shootTimer = stats.shootInterval * (0.5 + math.random() * 0.5),  -- 错开首次射击
        idleTimer = 0,  -- 无动作计时（安全阀用）
        hitFlashTimer = 0,
        alive = true,
    }
    table.insert(enemies_, enemy)
end

-- ============================================================================
-- 更新（不再有自动生成逻辑）
-- ============================================================================

function EnemySystem.Update(dt)
    for i = #enemies_, 1, -1 do
        local enemy = enemies_[i]
        if not enemy.alive then
            if enemy.node then
                enemy.node:Remove()
            end
            table.remove(enemies_, i)
        else
            UpdateEnemy(enemy, dt)
        end
    end
end

function UpdateEnemy(enemy, dt)
    -- 受击闪白恢复
    if enemy.hitFlashTimer > 0 then
        enemy.hitFlashTimer = enemy.hitFlashTimer - dt
        if enemy.hitFlashTimer <= 0 then
            enemy.model:SetMaterial(enemyMat_)
        end
    end

    local pos = enemy.node.position
    local targetY = anchorPosition_.y + Config.EnemyYOffset

    -- Y 平滑跟随锚点高度
    local newY = pos.y + (targetY - pos.y) * math.min(1.0, dt * 3.0)

    -- 沿屏幕横向巡逻（等距视角中横向 = 沿 (-X,+Z) / (+X,-Z) 方向）
    -- 简化为沿 X 轴移动（在屏幕底部区域左右晃动）
    local moveX = enemy.moveSpeed * enemy.moveDir * dt
    local newX = pos.x + moveX
    local newZ = pos.z

    -- 边界反弹：限制在锚点周围的活动范围
    local distFromAnchor = Vector3(newX - anchorPosition_.x, 0, newZ - anchorPosition_.z):Length()
    if distFromAnchor > Config.EnemySpreadRange then
        enemy.moveDir = -enemy.moveDir
        newX = pos.x
    end

    enemy.node.position = Vector3(newX, newY, newZ)

    -- 射击计时
    enemy.shootTimer = enemy.shootTimer - dt

    -- 无动作计时（用于安全阀：如果一直没射击认为是idle）
    if enemy.shootTimer > 0 then
        enemy.idleTimer = enemy.idleTimer + dt
    else
        enemy.idleTimer = 0  -- 射击了就重置
    end
end

-- ============================================================================
-- 安全阀：强制移动异常敌人
-- ============================================================================

function EnemySystem.ForceEnemyTowardPlayer(playerPos)
    for _, enemy in ipairs(enemies_) do
        if enemy.alive and enemy.idleTimer > Config.EnemyIdleTimeout then
            -- 强制向玩家方向移动
            local dir = (playerPos - enemy.node.position):Normalized()
            enemy.node.position = enemy.node.position + dir * enemy.moveSpeed * 0.016
            enemy.idleTimer = 0
        end
    end
end

-- ============================================================================
-- 安全阀：对最后一个敌人施加流血
-- ============================================================================

function EnemySystem.ApplyBleedToLast(dps, dt)
    if #enemies_ == 1 and enemies_[1].alive then
        local enemy = enemies_[1]
        enemy.hp = enemy.hp - dps * dt
        if enemy.hp <= 0 then
            enemy.alive = false
            return true  -- 流血致死
        end
    end
    return false
end

-- ============================================================================
-- 强制清场（安全阀超时）
-- ============================================================================

function EnemySystem.ForceKillAll()
    for _, enemy in ipairs(enemies_) do
        if enemy.alive then
            enemy.alive = false
        end
    end
    print("[EnemySystem] Force killed all enemies (safety valve)")
end

-- ============================================================================
-- 受伤 & 死亡
-- ============================================================================

function EnemySystem.DamageEnemy(enemy, damage)
    enemy.hp = enemy.hp - damage
    enemy.hitFlashTimer = 0.1
    enemy.model:SetMaterial(enemyHitMat_)

    if enemy.hp <= 0 then
        enemy.alive = false
        return true  -- 击杀
    end
    return false
end

-- ============================================================================
-- 获取敌人列表（供碰撞检测使用）
-- ============================================================================

function EnemySystem.GetEnemies()
    return enemies_
end

-- ============================================================================
-- 获取需要射击的敌人（shootTimer <= 0 的）
-- ============================================================================

function EnemySystem.GetReadyToShoot()
    local shooters = {}
    for _, enemy in ipairs(enemies_) do
        if enemy.alive and enemy.shootTimer <= 0 then
            enemy.shootTimer = enemy.shootInterval
            table.insert(shooters, enemy)
        end
    end
    return shooters
end

-- ============================================================================
-- 获取活跃敌人数量
-- ============================================================================

function EnemySystem.GetAliveCount()
    local count = 0
    for _, enemy in ipairs(enemies_) do
        if enemy.alive then count = count + 1 end
    end
    return count
end

-- ============================================================================
-- 清除所有敌人
-- ============================================================================

function EnemySystem.Clear()
    for _, enemy in ipairs(enemies_) do
        if enemy.node then
            enemy.node:Remove()
        end
    end
    enemies_ = {}
    print("[EnemySystem] Cleared all enemies")
end

return EnemySystem
