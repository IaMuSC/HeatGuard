# 水豚動畫規格（給 Gemini 生圖用）

## 一、全域規格（所有圖共用）

| 項目 | 規定 |
|---|---|
| 尺寸 | 512×512 px |
| 格式 | PNG，透明背景（RGBA） |
| 地面線 | 身體底部貼齊 y≈483 px |
| 右緣 | 身體右緣約 x≈460 px（以 desk_sleep.png 為準） |
| 縮放 | 不放大、不縮小、不裁切 |
| 風格 | 線條、配色、陰影與 desk_sleep.png 相同 |
| 朝向 | 與 desk_sleep.png 相同 |
| 禁止 | 文字、背景色塊、多餘道具、地面以外的投影 |
| 橘子 | 與 orange.png 同一顆，大小相同 |
| 特效 | 熱氣、汗珠、槓鈴全部畫在圖裡，程式不另外疊加 |

## 二、參考圖（每次生圖都要上傳）

| 參考圖 | 用途 |
|---|---|
| `desk_sleep.png` | 角色、風格、尺寸、地面線 |
| `orange.png` | 橘子外觀 |
| `onsen_1.png` | 泡溫泉組的姿勢與水面高度 |
| `lift_1.png` | 硬舉組的姿勢 |

## 二之一、正常組（醒著，溫度與 CPU 都正常）

**基礎**：坐著放鬆，姿勢與 `idle.png` 相同（正面、坐姿、雙手放在肚子前）。`idle.png`、`wave_1.png`、`wave_2.png` 沿用現有圖。

| 檔名 | 畫面 | 說明 |
|---|---|---|
| `wave_1.png` | 揮手 A | 現有圖，沿用 |
| `wave_2.png` | 揮手 B | 現有圖，沿用 |
| `idle.png` | 放鬆坐姿 | 現有圖，沿用 |

**伸懶腰的連貫動作（一組 4 張，全部是新圖）**

| 順序 | 檔名 | 畫面 | 說明 |
|---|---|---|---|
| 1 | `idle.png` | 放鬆坐姿 | 起點，沿用 |
| 2 | `stretch_up.png` | 準備伸展 | 雙手從肚子前抬到胸前，身體微微往上，眼睛開始瞇 |
| 3 | `stretch.png` | 伸懶腰 | 雙手往上舉過頭頂，身體向上拉長，眼睛半閉，嘴角微笑 |
| 4 | `stretch_down.png` | 放鬆回來 | 雙手從頭頂慢慢放下到胸前，身體回到坐姿，表情仍放鬆 |
| 5 | `idle.png` | 放鬆坐姿 | 回到起點，沿用 |

**共同規定**：
- 坐姿、角色、配色、尺寸與 `idle.png` 一致；底部貼齊 y≈483。
- 四張的身體位置（臉、肚子、腳）不能跑掉，只有手臂與上半身有變化。
- 不畫汗、熱氣、槓鈴。

提示詞重點：`Pose and expression: sitting capybara, arms raised above the head, back slightly arched, eyes half closed, relaxed smile.`（`stretch_up` 與 `stretch_down` 用中間姿勢描述。）

**程式端（參考）**：
- 伸懶腰期間，暫停上下跳與傾斜，只播這 4 張，順序為 1 → 2 → 3 → 4 → 5。
- 整段約 3 秒（每張約 0.6 秒，停留在 `stretch.png` 約 0.8 秒）。
- 每隔約 60 秒播一次，播完後回到 `wave_1 → wave_2 → wave_1 → idle` 循環。
- 時間為建議值，確認後再實作。

## 三、發燒組（躺著）

**基礎**：躺姿同 `desk_sleep.png`。頭頂有白色退熱貼，退熱貼中央放一顆橘子。
**固定**：退熱貼與橘子的位置、大小在三張圖中完全相同。

| 檔名 | 表情 | 說明 |
|---|---|---|
| `fever_1.png` | 微燒 | 眉頭微皺，嘴閉，額頭少量汗 |
| `fever_2.png` | 發燒 | 眉頭緊，嘴微張，臉頰泛紅，汗珠 |
| `fever_3.png` | 高燒 | 閉眼，嘴張，臉紅，汗多 |

（不做眨眼等細節變化，三張即可。）

## 四、泡溫泉組（坐在溫泉裡）

**基礎**：姿勢與水面高度同 `onsen_1.png`。

| 檔名 | 表情 | 說明 |
|---|---|---|
| `onsen_steam.png` | 熱氣 | 平靜表情，身旁畫有白色熱氣（熱氣畫在圖裡） |
| `onsen_sweat.png` | 流汗 | 表情略皺，臉上畫有 1～2 滴汗珠（汗珠畫在圖裡） |
| `onsen_tongue.png` | 吐舌 | 吐舌，眼睛半閉（散熱表情） |

## 五、硬舉組（同一姿勢系列）

**基礎**：姿勢依 `lift_1.png`。槓鈴畫在圖裡，左右位置、大小在各張圖中一致。

| 檔名 | 畫面 | 說明 |
|---|---|---|
| `lift_rest.png` | 休息 | 槓鈴放在地上，水豚站著，手放下 |
| `lift_grab.png` | 彎腰拿槓 | **新增**：身體往前彎腰，雙手抓住地上的槓鈴，槓鈴還在地上，背部微弓，表情專注（放在休息與發力之間） |
| `lift_pull.png` | 發力 | 雙手抓槓，槓鈴剛離地 |
| `lift_top.png` | 頂端 | 槓鈴舉到最高，身體挺直 |
| `lift_drop.png` | 丟槓 | 槓鈴落地的瞬間，水豚鬆手 |
| `lift_bounce.png` | 槓彈起 | 槓鈴落地後彈起一小段，水豚看著槓 |

## 六、Gemini 生圖提示模板

```
Using the attached reference images as the strict reference for style,
character design, size and ground line, draw the same capybara character.

Canvas: 512×512 px, transparent PNG.
Body bottom sits exactly on the ground line; right edge at the same position
as in desk_sleep.png. Do not zoom, crop or change scale.

Pose and expression: {填入上表的「畫面」與「說明」}.
No text, no background, no extra props beyond what is described.
```

**一致性技巧**：每張都上傳同一組參考圖，並在提示中寫明「與參考圖的尺寸、地面線相同」。生完後量一次右緣與底部（與 desk_sleep.png 比較）。

## 七、程式端時序（參考，尚未實作）

| 狀態 | 順序 | 時間 |
|---|---|---|
| 發燒（關閉且紅燈） | fever_1 → fever_2 → fever_3 循環 | 每張約 3 秒 |
| 泡溫泉（黃／紅燈） | 基本 → 熱氣 → 流汗 → 吐舌（每 20～30 秒一次，持續約 3 秒） | 待定 |
| 硬舉（CPU 黃／紅燈） | rest 3s → pull 1.5s → top 1s（停頓）→ drop 0.2s → bounce 0.3s → rest | 見左 |
| 兩者都黃燈 | 溫泉 3 分鐘 ↔ 硬舉 3 分鐘 | 3 分鐘 |

## 八、待你確認

已確認：

- 熱氣、流汗、槓鈴、吐舌都畫在圖裡，程式不疊加。
- 發燒不做眨眼，三張表情即可。

程式端需要配合：關掉目前溫泉的汗滴與熱氣疊加，以及硬舉的程式槓鈴。

---

*本文件為規格草稿，確認後才開始生圖與改程式。*
