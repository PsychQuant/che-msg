## Why

第二次獨立審查 `che-archive-instagram` 時，還找到幾種情況會把沒有確認過的對話標成完整、漏掉或改寫看得到的文字、收進看不到的內容，或把檔案留在不該放的目錄（#129）。

## What Changes

- 檔案取得正式檔名之後，再問系統這個目錄現在在哪裡，對那個位置檢查 `.claude` 與 git；不符合就刪掉檔案並回報失敗。
- git 只有明確回答「這裡與上層都沒有 repo」才算不在工作樹裡；其他失敗一律拒絕。上層每一個工作樹都要忽略輸出檔。
- 輸出路徑不是目錄時（例如 FIFO）立刻拒絕，不等待。檔案的權限經由已開啟的檔案設成 0600 並讀回確認。
- 往下捲的回覆報出的高度也要一致。往上捲到上限仍沒有穩定時，開頭算沒有確認。
- 依每次讀取的實際位置判斷每個地方是否讀過兩次；只讀過一次的地方讓結果不完整。
- 「查看個人檔案」本身要看得到而且置中，才算個人檔案卡；卡片上面有任何內容，開頭就算沒有確認。
- 看不到的連結與圖片不收。文字開頭與結尾的空白，頁面有顯示就保留。`display: contents` 的元素依文字實際的位置擷取。文字容器以外的表情符號圖片，收成文字。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `instagram-archive`: 完整的條件、頁面項目的擷取與輸出目錄的檢查更嚴格。

## Impact

- Affected specs: instagram-archive
- Affected code:
  - New: (none)
  - Modified: plugins/che-archive-instagram/
  - Removed: (none)
