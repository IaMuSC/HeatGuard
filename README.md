# 合蓋不睡（HeatGuard）

繁體中文 | [English](README.en.md) | [日本語](README.ja.md) | [한국어](README.ko.md)

macOS 選單列 app。開啟後，Mac 合上螢幕仍會繼續工作；過熱、CPU 過高或電量不足時會恢復睡眠。

> **沒有免密碼權限時，安全截止無法自動恢復睡眠。** 請先安裝權限，也不要把運作中的電腦放進包包。

## 安裝

- 需要 macOS 13 以上（Apple Silicon 與 Intel）。
- 從 [GitHub Releases](https://github.com/IaMuSC/HeatGuard/releases) 下載。
- app 未經 Apple 公證。第一次開啟會被擋下：到「系統設定」→「隱私權與安全性」按「仍要打開」。

## 使用

選單列按「開啟合蓋不睡」開啟，再按一次關閉。門檻、自動開關、通知與語言在「設定…」。

## 安全截止

| 項目 | 預設 |
| --- | --- |
| CPU | 75% 警示；85% 只在讀不到溫度時關閉 |
| 溫度 | 65°C 警示，80°C 關閉（Intel 讀不到溫度，此項無效） |
| 系統熱狀態 | serious / critical 立即關閉 |
| 電池 | 使用電池且 20% 以下時關閉 |
| 拔除電源、定時關閉 | 預設不啟用 |

截止後不會自動重新開啟。這些機制不保證硬體不受損。

## 自動開啟與關閉

在「設定… → 自動開啟」勾選要監看的工具。工具執行時自動開啟；工具結束或時間到時，會先詢問 10 秒，沒回應就關閉。此功能需要免密碼權限。

## 查看耗電程式

點選單列圖示可看到占用 CPU 前三名（占整台電腦的比例）。一般 App 和背景程式可在確認後結束；系統程序不能。未儲存的工作可能遺失。

## 免密碼權限

在「設定…」按「安裝…」，輸入一次管理員密碼。規則寫在 `/etc/sudoers.d/heat-guard-off`，只允許下面兩個命令：

```
<user> ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 1, /usr/bin/pmset -a disablesleep 0
```

要移除，在設定中按「移除…」。

## 更新

在「設定 → 一般」檢查更新，有新版時按「立即下載並更新」。更新前請先關閉合蓋不睡。1.1.3 需手動下載一次。

## 隱私與捐款

不蒐集個人資料，只有檢查更新時連線 GitHub（可關閉）。選單中的公益捐款只是 [芒草心慈善協會](https://www.homelesstaiwan.org/) 的連結，HeatGuard 不經手款項。

## 解除安裝

1. 關閉合蓋不睡與開機自動啟動。
2. 在設定中移除免密碼權限。
3. 將 `HeatGuard.app` 丟到垃圾桶。

裝過當機復原工具的話，請改在原始碼資料夾執行 `sudo bash scripts/uninstall.sh`。

## 開發

```sh
./Tests/run-tests.sh
./build.sh
./release.sh
```

當機後自動恢復睡眠（選用）：`bash scripts/install-watchdog.sh`。AI 代理說明見 `skills/heatguard-agent/SKILL.md`。

[MIT License](LICENSE)。溫度讀取使用 [macmon](https://github.com/vladkens/macmon)，見 `THIRD_PARTY_NOTICES.md`。
