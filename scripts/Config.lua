-- ============================================================================
-- Config.lua - 全局数值配置
-- 跳跃 + 射击 + Roguelike 混合游戏
-- ============================================================================

local Config = {}

-- ============================================================================
-- 平台
-- ============================================================================
Config.PlatformSize = 1.2           -- 所有平台统一尺寸
Config.PlatformGap = 2.0            -- 所有平台统一间距（中心到中心距离）
Config.PlatformHeight = 0.6
Config.PlatformCount = 2            -- 当前 + 下一个目标平台
Config.PlatformKeepBehind = 0       -- 严格两格：当前 + 下一个，不保留旧平台

-- ============================================================================
-- 玩家
-- ============================================================================
Config.PlayerSize = 0.3
Config.PlayerHeight = 0.5
Config.PlayerMoveSpeed = 2.5        -- 平台上移动速度(m/s)
Config.PlayerMaxHP = 5              -- 最大生命值
Config.PlayerInvincibleTime = 1.5   -- 受伤后无敌时间(秒)
Config.PlayerBaseDamage = 1         -- 基础子弹伤害
Config.PlayerBaseFireRate = 0.3     -- 基础射击间隔(秒)

-- ============================================================================
-- 跳跃
-- ============================================================================
Config.JumpMaxPower = 6.0
Config.JumpChargeSpeed = 5.0
Config.JumpBaseHeight = 5.0
Config.JumpHeightFactor = 0.5
Config.JumpMaxHeight = 9.0
Config.SquashSpeed = 3.0
Config.SquashMin = 0.6

-- ============================================================================
-- 着陆判定
-- ============================================================================
Config.PerfectRange = 0.15
Config.ComboMax = 10

-- ============================================================================
-- 相机
-- ============================================================================
Config.CameraHeight = 8.0
Config.CameraDistance = 6.0
Config.CameraSmooth = 3.0

-- ============================================================================
-- 物理
-- ============================================================================
Config.Gravity = -25.0
Config.FallThreshold = -3.0

-- ============================================================================
-- 战斗系统 - 玩家子弹
-- ============================================================================
Config.BulletSpeed = 12.0           -- 玩家子弹速度(m/s)
Config.BulletSize = 0.08            -- 玩家子弹半径
Config.BulletFireRate = 0.3         -- 射击间隔(秒)
Config.BulletDamage = 1             -- 玩家子弹伤害
Config.BulletLifetime = 3.0         -- 子弹存活时间(秒)

-- ============================================================================
-- 战斗系统 - 敌人（基础值，波次系统会覆盖）
-- ============================================================================
Config.EnemyMoveSpeed = 1.5         -- 敌人水平移动速度(m/s)
Config.EnemySize = 0.3              -- 敌人大小
Config.EnemyHP = 2                  -- 基础生命值
Config.EnemyShootInterval = 2.5     -- 敌人射击间隔(秒)
Config.EnemyBulletSpeed = 4.0       -- 敌人子弹速度(m/s)
Config.EnemyBulletSize = 0.06       -- 敌人子弹半径
Config.EnemyBulletDamage = 1        -- 敌人子弹伤害
Config.EnemyYOffset = 0.5           -- 敌人Y偏移（平台上方）
Config.EnemyForwardOffset = 4.5     -- 敌人区域相对当前平台朝屏幕上方的偏移距离
Config.EnemyLateralSpread = 3.2     -- 敌人在屏幕横向上的铺开宽度
Config.EnemyDepthJitter = 0.6       -- 敌人沿屏幕上方方向的随机深度扰动
Config.EnemySpreadRange = 2.5       -- 敌人沿屏幕横向的活动范围

-- ============================================================================
-- 波次系统
-- ============================================================================
Config.WaveStartDelay = 0.5         -- 着陆到敌人生成的延迟(秒)
Config.WaveEnemyBase = 2            -- 基础敌人数量
Config.WaveEnemyGrowth = 0.5        -- 每波增加数量系数 (公式: base + floor(wave * growth))
Config.WaveEnemyMax = 6             -- 单波最大敌人数
Config.WaveClearJumpLock = true     -- 清敌后才能跳跃（设计文档要求）

-- 安全阀
Config.WaveSafetyTimeout = 30       -- 波次最大时长(秒)，超时强制清场
Config.EnemyIdleTimeout = 10        -- 敌人无攻击行为超时(秒)，强制移向玩家
Config.LastEnemyBleedTime = 8       -- 仅剩1敌时，超时开始流血(秒)
Config.LastEnemyBleedDPS = 1        -- 流血伤害/秒

-- ============================================================================
-- Buff 系统
-- ============================================================================
Config.BuffFloatHeight = 0.8        -- Buff 浮空高度(米)
Config.BuffRotateSpeed = 90         -- 旋转速度(度/秒)
Config.BuffBobAmplitude = 0.1       -- 上下浮动幅度(米)
Config.BuffBobSpeed = 2.0           -- 上下浮动频率(Hz)
Config.BuffPickupRange = 0.4        -- 拾取判定距离(米)
Config.BuffTypes = 5                -- Buff 种类数量
Config.BuffRadius = 0.2             -- Buff 球体半径

-- Buff 保底权重阈值
Config.BuffHealBoostThreshold_Low = 0.4   -- HP比 <= 此值时大幅提升回血权重
Config.BuffHealBoostThreshold_Mid = 0.6   -- HP比 <= 此值时略微提升回血权重

-- Buff 颜色 (ID -> Color)
Config.BuffColors = {
    Color(1.0, 0.85, 0.0, 1.0),    -- 1: 攻速提升 - 黄色
    Color(1.0, 0.2, 0.2, 1.0),     -- 2: 伤害加倍 - 红色
    Color(0.2, 1.0, 0.3, 1.0),     -- 3: 生命恢复 - 绿色
    Color(0.2, 0.5, 1.0, 1.0),     -- 4: 移速提升 - 蓝色
    Color(0.95, 0.95, 1.0, 1.0),   -- 5: 护盾     - 白色
}

Config.BuffNames = {
    "攻速提升",
    "伤害加倍",
    "生命恢复",
    "移速提升",
    "护盾",
}

return Config
