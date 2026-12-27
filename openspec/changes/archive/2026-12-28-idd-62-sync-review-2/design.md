## Context

`idd-62-sync-review` 之後的第二次審查，架構不變。

## Goals / Non-Goals

**Goals:** 被放棄的請求沒有答案，被取消的歸檔不再讓任何檔案出現，`sync status` 不把紀錄說成現況。

**Non-Goals:** 下方 Risks 列出的情形。

## Decisions

### 先結束連線，再取消請求

反過來的話，取消會立刻叫醒歸檔，它的錯誤可能搶在連線結束之前送出。

### 舊的 relay 留到它的請求結束

TDLib 再次已登入時不立刻換一個新的 relay：兩個 relay 各有自己的佇列，會同時跑兩個請求。每次心跳再看一次就夠了。

## Risks / Trade-offs

- [有人用同一個 label 載入別的 job] → 接受；`launchctl print` 的狀態只說 label 有沒有載入，label 是我們自己的名稱。
- [快取目錄有會繼承的 ACL，狀態檔因此讓別人讀得到] → 接受；檔案不含憑證、名字或訊息。
- [同一個使用者在寫檔途中換掉目錄] → 接受；能這樣做的程序本來就能直接改那些檔案。
- [登入檢查的 30 秒是數輪詢的次數，Mac 很忙時會比 30 秒久] → 接受；只會多等一下。

## Migration Plan

同步程序還沒有發布，沒有要轉換的資料。

## Open Questions

(none)
