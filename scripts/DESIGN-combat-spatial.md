# 战斗系统空间设计方案

## 问题现象

1. 玩家子弹向屏幕右下方发射（红框标注的黄色发光点）
2. 敌人完全不可见（生成在视锥体外）

---

## 根因分析

### 等距相机参数

```
CameraHeight   = 8.0
CameraDistance  = 6.0
相机位置 = cameraTarget + (-6*0.35, 8, -6*0.35)
        = cameraTarget + (-2.1, 8, -2.1)
看向: cameraTarget
```

### 屏幕方向 ↔ 世界方向映射

```
          屏幕上方 (左上)
              ↑
              |   = 世界 (+X, +Z) 方向 = 跳跃前进方向
              |
  屏幕左 ←---●---→ 屏幕右
              |
              |   = 世界 (-X, -Z) 方向 = 朝相机方向
              ↓
          屏幕下方 (右下)
```

投影方向分量（归一化到 XZ 平面）：
- 屏幕上方 = `(+0.707, 0, +0.707)`
- 屏幕下方 = `(-0.707, 0, -0.707)`
- 屏幕水平(左) = `(-0.707, 0, +0.707)`
- 屏幕水平(右) = `(+0.707, 0, -0.707)`

### 旧代码的错误

| 项目 | 旧值 | 实际效果 |
|------|------|---------|
| 敌人偏移 | `cameraTarget + (-0.707*3, 1.5, -0.707*3)` | 距目标(-2.12, 1.5, -2.12)，几乎与相机同一XZ位置，在视锥底部/外 |
| 玩家子弹 | 方向 `(-0.707, -0.15, -0.707)` | 向屏幕右下飞，远离敌人 |

---

## 设计方案

### 游戏空间布局（俯视示意）

```
屏幕上方 / 世界 (+X, +Z) 方向
┌─────────────────────────────────────────┐
│                                         │
│          ◆ ◆ ◆  敌人巡逻区域            │
│         (浮空, Y偏移+2.0)               │
│              ↕ 子弹交火区               │
│                                         │
│              ● 玩家 (当前平台)           │
│                                         │
│         ■ ■  已经过的平台               │
│                                         │
└─────────────────────────────────────────┘
屏幕下方 / 世界 (-X, -Z) 方向
```

### 核心参数

```lua
-- 敌人生成在 cameraTarget 前方（屏幕上方）
EnemyAheadOffset = 3.5    -- 沿 (+0.707, 0, +0.707) 方向的偏移距离
EnemyYOffset     = 2.0    -- 高于 cameraTarget.y，浮空于平台上方
EnemySpreadRange = 2.5    -- 沿屏幕水平方向的巡逻范围

-- 玩家子弹向屏幕上方（前方）飞
PlayerBulletDir = Vector3(+0.707, +0.15, +0.707):Normalized()

-- 敌人子弹瞄准玩家位置（带散布）
EnemyBulletDir = (playerPos - enemyPos):Normalized() + randomSpread
```

### 方向定义汇总

| 元素 | 屏幕位置 | 世界方向 (XZ) | Y处理 |
|------|---------|--------------|-------|
| 敌人锚点 | 屏幕上半区 | cameraTarget + (+0.707, 0, +0.707) * 3.5 | cameraTarget.y + 2.0 |
| 敌人巡逻 | 沿屏幕水平 | (+0.707, 0, -0.707) 方向来回 | 保持Y不变 |
| 玩家子弹 | 向屏幕上方飞 | (+0.707, +0.15, +0.707) | 略微上升弧线 |
| 敌人子弹 | 向玩家飞 | (playerPos - enemyPos).Normalized() | 自动瞄准 |

---

## 需要修改的文件

### 1. Config.lua

```diff
- Config.EnemyBehindOffset = 3.0    -- 旧：靠近相机
+ Config.EnemyAheadOffset = 3.5     -- 新：远离相机（屏幕上方）
  Config.EnemyYOffset = 2.0          -- 调高，确保浮在平台上方可见
  Config.EnemySpreadRange = 2.5      -- 不变
```

### 2. EnemySystem.lua — SpawnEnemy()

```diff
  -- 方向常量：屏幕上方 = 世界(+X, +Z)
- local behindDir = -0.707
+ local aheadDir = 0.707
- local baseX = cameraTarget_.x + behindDir * Config.EnemyBehindOffset
- local baseZ = cameraTarget_.z + behindDir * Config.EnemyBehindOffset
+ local baseX = cameraTarget_.x + aheadDir * Config.EnemyAheadOffset
+ local baseZ = cameraTarget_.z + aheadDir * Config.EnemyAheadOffset
```

### 3. EnemySystem.lua — UpdateEnemy()

```diff
  -- 锚点跟随同样改为 ahead 方向
- local behindDir = -0.707
+ local aheadDir = 0.707
- local anchorX = cameraTarget_.x + behindDir * Config.EnemyBehindOffset
- local anchorZ = cameraTarget_.z + behindDir * Config.EnemyBehindOffset
+ local anchorX = cameraTarget_.x + aheadDir * Config.EnemyAheadOffset
+ local anchorZ = cameraTarget_.z + aheadDir * Config.EnemyAheadOffset
```

### 4. CombatSystem.lua — FirePlayerBullet()

```diff
  -- 玩家子弹朝屏幕上方飞（朝前方敌人）
- local bulletDir = Vector3(-0.707, -0.15, -0.707):Normalized()
+ local bulletDir = Vector3(0.707, 0.15, 0.707):Normalized()
```

### 5. CombatSystem.lua — FireEnemyBullet()

保持不变（已经是朝 playerPos 瞄准 + 散布，方向会自动正确）。

---

## 预期效果

1. 敌人出现在屏幕上半区域（玩家跳跃前进方向），红色球体清晰可见
2. 玩家子弹（黄色）从角色向屏幕上方飞出，命中前方敌人
3. 敌人子弹（紫红色）从屏幕上方向玩家飞来，形成弹幕
4. 玩家通过跳跃既能前进，也能躲避弹幕（一石二鸟的操作）
5. 相机移动时，敌人平滑跟随保持在画面上半区

---

## 游戏体验逻辑

```
玩家跳跃 → 前进方向与射击方向一致（向前）
         → 跳跃同时可以躲避弹幕
         → 敌人始终在前方视野内（可预判弹幕路径）
         → 自然的"边跳边打"体验
```
