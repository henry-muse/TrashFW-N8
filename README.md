# TrashFW-N8 — 老番 N8 中文版

翻版 EverDrive N8 繁體中文介面。解壓將 `EDFC` 放 SD 卡根目錄就開到。
Traditional Chinese interface for clone EverDrive N8. Unzip `EDFC` to the SD card root.

## 功能 / Features
- 16px 繁體中文介面，香港用字
- 開機 logo，撳掣跳過
- 設定儲存喺 SD 卡（改完撳「儲存在SD卡」）
- 主題、擴展音效音量、金手指、測試台模式、診斷
- FDS 音樂播完先入碟、手動入碟、Select+左換碟
- 自動畫面修復：認到 header mirroring 寫錯嘅 game，全屏提示撳 A 開始
- mapper 70 專用 RBF

## 安裝 / Install
先備份成個 `EDFC`（尤其 `SAVE` 同自己嘅 `DISKSYS.ROM`），再解壓覆蓋。已有設定唔好覆蓋 `SETTINGS.BIN`。FDS 要自備 `DISKSYS.ROM`，冇附送。唔好溝唔同版本檔案。

Back up `EDFC` first (especially `SAVE` and your own `DISKSYS.ROM`), then unzip over it. Do not overwrite an existing `SETTINGS.BIN`. FDS needs your own `DISKSYS.ROM`. Do not mix files from different versions.

## 已知問題 / Known issues
轉頁閃幾幀；中文檔名未支援；NSF 部分英文標籤；只喺一部翻版 N8 + RGB 原裝 Famicom 真機試過。

## Credits
TrashFW-N8 by **VintageGadgetHK** · Fork of OpenFirmware-EverDrive-N8-ChinaVersion by Luisk Aycardi · GPL-3.0-or-later · Fusion Pixel by TakWolf (SIL OFL 1.1) · AI assistance: Muse

## Source / 源碼
Based on OpenFirmware-EverDrive-N8-ChinaVersion v1.2.1. Build OS with cc65 (`make -C os`); mapper RBFs with Quartus II 13.0sp1 (`make -C hdl`). Upstream README/CHANGELOG/docs remain in this repository.
