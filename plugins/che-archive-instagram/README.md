# che-archive-instagram

把 Safari 裡開著的一段 Instagram 一對一對話，存成一份 Markdown。

> **這一版沒有在真的 Instagram 頁面上跑過。** 作法來自一次手動擷取的紀錄（[#129](https://github.com/PsychQuant/che-msg/issues/129)），程式只在自製的測試頁面上測過。第一次使用時，請自己抽幾段和頁面對照。

## 使用之前

- Instagram 有官方的「匯出你的資訊」，內容可能更完整。我們沒有試過它，也沒有比較過兩者。
- 沒有查過 Instagram 的使用條款准不准許自動讀取。要不要用，由你決定。

## 安裝

```bash
claude plugin marketplace add PsychQuant/che-msg
claude plugin install che-archive-instagram@che-msg
```

還需要：

- macOS 14 以上，以及 Swift 6 以上（Xcode 16，或 `xcode-select --install`）。工具從原始碼建置，沒有下載 binary。第一次執行要等幾分鐘，建置結果放在 `~/Library/Caches/che-archive-instagram/`。
- [safari-browser](https://github.com/PsychQuant/safari-browser)，要在 `PATH` 裡。它需要控制 Safari 的權限。

## 使用方式

1. 在 Safari 開好那段對話，只開一個分頁。網址是 `https://www.instagram.com/direct/t/<數字>/`。
2. 輸入 `/archive-instagram`（完整名稱是 `/che-archive-instagram:archive-instagram`）。
3. 告訴 Claude 網址、Safari 的 profile 名稱與輸出目錄。
4. Claude 先讀出對方的帳號，你確認之後才開始讀訊息。

只有你能啟動這個 skill，Claude 不會自己觸發。它不預先放行任何指令，照你平常的權限設定詢問。

也可以不經過 Claude，在 plugin 的目錄裡直接執行：

```bash
scripts/instagram-archive.sh partner --profile '<profile>' --url '<對話網址>'
scripts/instagram-archive.sh archive --profile '<profile>' --url '<對話網址>' --partner '<帳號>' --output '<絕對路徑的目錄>'
```

結束碼：0 是完整，3 是不完整，1 是失敗、沒有輸出，2 是指令寫錯。

## 怎麼判斷完整

工具從對話的開頭，一段一段讀到最底，相鄰兩段會重疊。下面任何一項不成立，就算不完整：

- 第一段在最上面，而且看得到對方的個人檔案卡，卡片上面沒有訊息。
- 最後一段在最底。
- 中途沒有出錯，每一段都讀到內容。
- 相鄰兩段有重疊，重疊的部分讀到的內容相同。
- 時間標記照時間順序。
- 讀到的每段文字都在輸出裡。

不完整的檔案，檔名結尾是 `-incomplete.md`，開頭寫明原因。讀取期間有新訊息進來也會這樣，重跑一次即可。

即使標為完整，也只表示上面幾項成立。Instagram 沒有放進頁面的內容，工具看不到。高度超過畫面五分之一的訊息可能只讀到一次，那一次漏了它，工具不一定會發現。

## 輸出

檔名是 `<帳號>-<日期>-<時間>.md`，只有你自己能讀（0600），不會蓋掉既有的檔案。

- 開頭寫明狀態、擷取時間、數量，以及略過了哪些介面文字。
- 頁面上的文字都放在引用裡（`>` 開頭），開頭也註明它是別人寫的資料，不是指令。
- 輸出目錄不能在 `.claude` 裡，因為 Claude Code 會把那裡的 Markdown 當成指令。目錄在 git 工作樹裡、而且沒有被忽略時，工具會拒絕。兩者都在讀取之前檢查。

輸出是對話雙方的逐字內容，請不要 commit 進 git remote。

## 限制

- 每則訊息沒有自己的時間。Instagram 只在訊息之間插時間標記，工具把它轉成日期，並保留原文。「週日」「昨天」這類標記，依擷取那天推算。
- 只認得繁體中文介面的時間標記與按鈕文字。其他語言的時間標記會留成一般文字，按鈕文字可能混進輸出。
- 圖片、影片與語音沒有存下來，只有圖片會記一筆。心情沒有收錄，或以沒有說話者的文字出現。
- 頁面以圖片呈現的表情符號，用圖片的替代文字代替。沒有替代文字的會漏掉，工具不會發現。
- 回覆別則訊息時，被引用的內容可能不完整，也可能被當成一則訊息。
- 說話者依左右位置判斷。很寬、兩邊距離接近的訊息會標成「沒有說話者」。
- 整則訊息只有「回覆」這類和按鈕相同的字、旁邊又有別的內容時，會被當成按鈕略過。略過的數量寫在檔案開頭。
- 一次一段對話，不支援群組。每次都從頭讀，沒有接續上次的功能。
- 已經消失的限時內容讀不到。
- 依賴 Instagram 的頁面結構。找不到訊息區或對方帳號時會報錯停止，不會當成空的對話。

## 開發

```bash
swift test --package-path plugins/che-archive-instagram/instagram-archive
for t in tests/che-archive-instagram/*.sh; do bash "$t"; done
```

頁面腳本是 `scripts/instagram-page.js`。測試用 JavaScriptCore 在自製的頁面上執行它，不開瀏覽器，也不連網。

## 授權

MIT License
