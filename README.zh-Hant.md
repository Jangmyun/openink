<p align="center">
  <img src="docs/images/icon.png" width="128" height="128" alt="OpenInk App 圖像">
</p>

<p align="center">
  <a href="README.md">English</a> · <a href="README.ko.md">한국어</a> · <a href="README.ja.md">日本語</a> · <a href="README.zh-Hant.md">繁體中文</a> · <a href="README.de.md">Deutsch</a> · <a href="README.fr.md">Français</a> · <a href="README.es.md">Español</a> · <a href="README.pt-BR.md">Português (Brasil)</a> · <a href="README.it.md">Italiano</a>
</p>

# OpenInk

一款開放原始碼的 iPad 手寫筆記 App，讓手寫內容變成區塊。

**[從 App Store 下載](https://apps.apple.com/app/id6843277494)**（免費，需要 iPadOS 26 或以上版本）

OpenInk 的目標是涵蓋 GoodNotes 和 Notability 的功能——書寫手感、PDF 註解、
錄音同步、手寫搜尋——並加上無限畫布與區塊格式
（圖表、心智圖、看板），這些區塊可以直接嵌在筆記中，也可以獨立成一份筆記。

> 狀態：早期階段。已在 App Store 上架；筆記會透過 iCloud 雲碟在裝置之間同步。

## 功能

- **無限筆記**：使用 GPU 繪製的紙面（點狀、方格、橫線，任何顏色），縮放時依然流暢，並支援
  **框架**：可命名的區域，能連同內容一起搬移、快速跳轉，也能單獨分享。
- **頁面筆記**：A4 或 Letter，直向或橫向，橫線／方格／點狀／康乃爾範本，
  自動新增下一頁，透過頁面總覽跳轉，拖移即可重新排序，插入與刪除頁面，頁面書籤。
- **匯入** PDF、影像和文件（Word、PowerPoint、Excel、HTML、RTF、純文字）成為頁面筆記。
- **PDF**：直接在匯入的 PDF 上書寫（分塊繪製，任何縮放比例都清晰）；其中的文字可以搜尋，
  目錄位於頁面選單中，頁與頁之間也能插入空白頁。
- **縮放視窗**方便寫小字，無限筆記有**小地圖**，還有**筆記內搜尋**。
- **筆**：原子筆、鋼筆、鉛筆、細字筆和螢光筆，可編輯的顏色與粗細欄位，
  最近使用的顏色、喜好的筆、兩種橡皮擦模式。
- **遮蓋膠帶**用於自我測驗：在答案上畫一條不透明的帶子，點一下即可揭開或重新遮蓋；
  可一次遮蓋或揭開所有膠帶；和筆一樣，畫完按住就能變成直線帶子或形狀。輸出時會印出遮蓋狀態的膠帶，可當作小考使用。
- **印章**：在筆記上點一下即可蓋上 👍 ❤️ ⭐️ ✅ ❓ ❗️ 🔥 💡 作為標記，再點一下即可移除。
- **套索**：圈選筆跡、圖片、文字方塊和表格來選取，接著拖移選取框來搬移、拖移角落來
  調整大小，或拖移頂端的把手來旋轉筆跡；
  點一下選取框可剪下、拷貝、複製和刪除，或使用**轉換為文字**：手寫字會在裝置上辨識（Vision，使用
  裝置語言或在「設定」中選擇的語言），保留原本書寫的分行，並在拷貝或分享前顯示出來供你修正。
- **畫完按住**，即可把潦草的直線、圓形、矩形或三角形變成工整的形狀。
- **Apple Pencil** 點兩下與擠壓（快速調色盤），兩指點一下還原，三指點一下重做。
- **可移動的工具列**：可停靠在任一邊緣，或讓它浮動；按住工具列即可選擇項目並重新排序。
  再點一下筆即可在原子筆、鋼筆、鉛筆和單線筆之間切換。
- 筆記上的**照片與文字方塊**，支援還原、字體大小，且文字方塊會保持在鍵盤上方。
  按住空白處（或按下 ⌘V）即可在該處貼上圖片、文字或拷貝的筆跡，包括透過「通用剪貼板」
  從其他 Apple 裝置拷貝的內容。
- **照片編輯**：裁切（非破壞性，可重置）、不透明度、邊框、圓角，以及透過圖片上方的把手
  自由旋轉（會對齊直角）——在螢幕、輸出檔和縮覽圖中都一致。
- **筆記庫**：像 Finder 一樣瀏覽——「所有筆記」和每個資料夾都會同時顯示其中的資料夾與筆記——
  支援巢狀資料夾（路徑導覽、可收合的側邊欄、透過選單或拖移
  搬移資料夾、每個資料夾可設定顏色以及 SF Symbol 或表情符號圖像）、選取模式可一次搬移、加入喜好項目或刪除多則筆記
  （或將它們拖移到資料夾上）、最近項目、喜好項目、依日期或名稱排序資料夾和筆記（資料夾置頂或混合排列），
  或拖移成你自己的順序，以及跨標題、手寫字（Vision，使用與「轉換為文字」相同的語言；
  語言變更後會逐步重新建立索引）和 PDF 文字的搜尋。
- **錄音**：與手寫同步錄音。邊書寫邊錄下課堂或會議，播放時會反白當下寫的筆跡，點一下筆跡就跳到那個時間點。以低位元率 AAC 存在筆記內，螢幕鎖定時也能繼續錄音，並可在裝置上聽寫成可搜尋的文字。
- **文字文件**：以打字為主的筆記，標題、清單、引言、表格和手寫草圖帶都在同一個連續頁面中；在支援的裝置上可使用 Apple 書寫工具，並可輸出為 PDF、Markdown 或純文字。
- **數學**：以 LaTeX 輸入的公式，在畫布上和 PDF 中都排版清晰，並提供即時預覽的編輯器；還有函數圖、圖表、心智圖、流程圖、便利貼，以及可當作小型資料庫使用的表格（具類型的欄位、排序、篩選）。
- **標籤頁與並排顯示**，用法和瀏覽器一樣：打開的筆記會保留為標籤頁；兩則筆記可以
  在同一個標籤頁中並排顯示（在標籤列中顯示為相連的一組），並有把手可調整兩者的寬度。
- **筆記庫的其他功能**：標籤、「最近刪除」（30 天）、備份與回復、在個別視窗中打開筆記。
- **以 PDF 或 PNG 分享**，包含紙張、PDF 頁面、圖片、文字和筆跡，與螢幕上所見一致——原子筆和單線筆的筆跡在 PDF 中保持向量格式。
- **韓文、英文、日文、繁體中文、德文、法文、西班牙文、葡萄牙文(巴西)與義大利文**介面。

## 原則

- **一切都是區塊。** 筆跡群組、文字、框架以及未來的格式都共用同一棵區塊樹，
  因此頁面筆記、無限筆記和文字文件可以互相轉換。
- **本機優先。** 筆記儲存在裝置上，並透過 iCloud 同步。沒有伺服器。
- **免費且開放。** 採用 AGPL-3.0 授權，沒有付費方案：任何以 OpenInk 為基礎進行開發的人，也必須公開自己的原始碼。

## 專案結構

```
App/                      SwiftUI app (iPadOS 26+)
Packages/OpenInkCore/     Block model and storage, platform-independent and unit-tested
docs/                     Architecture, development guide, decision records, roadmap and todo
project.yml               XcodeGen spec (the .xcodeproj is generated, not committed)
AGENTS.md                 Working rules for contributors and AI agents
```

## 開始使用

需求：Xcode 27 以上版本、[XcodeGen](https://github.com/yonaskolb/XcodeGen)。

```sh
brew install xcodegen
xcodegen generate
open OpenInk.xcodeproj
```

不使用 Xcode 執行核心測試：

```sh
cd Packages/OpenInkCore && swift test
```

建置、使用除錯啟動參數在裝置上檢查、自我測試以及在地化，請參閱
[docs/development.md](docs/development.md)。

## 參與貢獻

歡迎提交錯誤回報、想法和 pull request——使用韓文或英文皆可。

- [CONTRIBUTING.md](CONTRIBUTING.md)：如何提交 issue 和發送 pull request
- [AGENTS.md](AGENTS.md)：人類與 AI 代理（Claude Code、Codex、Copilot 等）共同遵守的工作規則
- [決策紀錄](docs/decisions/README.md)：維護者做了哪些決定，以及原因
- [架構](docs/architecture.md)與[文件地圖](docs/README.md)

## 授權

[GNU AGPL-3.0](LICENSE)（或更新版本），並附加一項許可：只要公開完整原始碼，即可透過 Apple 的 App Store 等 App 商店發佈；請參閱 [NOTICE.md](NOTICE.md)（[0027](docs/decisions/0027-copyleft-license.md)）。2026-12-13 之前發佈的程式碼採用 MIT 授權。

第三方：[SwiftMath](https://github.com/mgriebling/SwiftMath)（MIT）及其數學字體（GUST Font License、SIL OFL 1.1），用於數學區塊（[0021](docs/decisions/0021-math-blocks.md)）。App 會在「設定 › 開放原始碼授權」中列出這些項目。
