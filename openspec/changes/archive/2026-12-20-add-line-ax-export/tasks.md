## 1. 匯出與讀取

- [x] 1.1 實作「本機存檔與查詢」的檔案界線和 Parse and query an explicit local export，以 ExportReaderTests 驗證輸入、排序、缺漏與識別碼。
- [x] 1.2 [after: 1.1] 完成「匯出操作」中的 Control only the selected chat without the pointer 與 Confirm a new chat export，透過 CaptureTests、執行檔檢查及授權範圍內的測試確認動作界線。
- [x] 1.3 [after: 1.2] 完成 Keep exports independent from native access，以 MCP stdio 測試驗證五項查詢、來源與原生模式隔離。
- [x] 1.4 [after: 1.3] 補上操作說明及實機限制，以 swift test、swift build -c release、spectra validate 及文件核對驗收。

## 2. 實機匯出驗證

- [x] 2.1 [after: 1.4] 完成「接續已確認的儲存視窗」的焦點和路徑檢查，使用 CaptureTests、CaptureFileTests 和 test_capture.py 確認不重送指令、不控制滑鼠、不覆蓋檔案，更新操作說明。
- [x] 2.2 [after: 2.1] 核對使用者展開「⋮」後的實機操作紀錄。須確認焦點位在唯一的「儲存聊天」、送出空白鍵後由使用者和輔助使用介面共同確認視窗已開啟。
- [x] 2.3 [after: 2.2] 在同一個已授權的測試聊天室實際另存並驗證新檔。以 line-capture 的 saved 狀態和正數訊息筆數驗收，僅記錄統計，不顯示內文。

## 3. LINE 26.7.0 單次背景下載（#139）

- [x] 3.1 [after: 2.3] 完成「明確授權」與 Request permission explicitly。用權限替身與 CLI 測試確認請求和檢查分離、範圍限 LINE、未核准不報成功。
- [x] 3.2 [after: 3.1] 更新 1.2 的選單辨識以符合 Recognize the LINE chat menu。用 CaptureTests 驗證分隔群組、相鄰按鈕、AXDialog、重複目標和舊版選單。
- [x] 3.3 [after: 3.2] 補強「明確授權」的可見引導視窗。以 LinePermissionTests 驗證未獲授權才開啟、檢查不顯示視窗、結果重新檢查，以 --setup 驗證視窗可顯示。
- [x] 3.4 [after: 3.3] 完成「不搶焦點的單次下載」與 Download a single chat in the background 的背景防護及檔案處理。用流程與 CaptureFileTests 驗證前景事件、拒絕送鍵、取消、來源限制、檔案權限與不可取代。
- [x] 3.5 [after: 3.4] 依「Supersedes 1.2、1.3 的匯出限制」更新 MCP 介面並同步使用說明和比較表。用 swift test、正式版 stdio 驗證下載、參數拒絕、重入限制和查詢模式隔離，核對文件及規格。
變更紀錄：3.6 的原生存檔實機驗收未通過，已由「Supersedes 3.4、3.5 的原生下載路徑」取代。儲存視窗關閉時曾發生 line_activated。僅保留原生匯出的獨立互動選項，MCP 與 save 改由 4.3 驗證。

## 4. 背景選取視窗與 che-msg 整合

- [x] 4.1 [after: 3.5] 依「Supersedes 手動切換視窗」完成 Address an open LINE window by title。用合成視窗、DownloadServiceTests 和 stdio 測試確認目標唯一、拒絕變動、未指定目標的相容性及錯誤不洩漏名稱。
- [x] 4.2 [after: 4.1] 依「Supersedes 僅限已開啟視窗」完成 Switch to one named chat and restore。用合成切換測試驗證成功、失敗、外部干預、防止重複下載及還原結果，實機只檢查已授權的控制項。
- [x] 4.3 [after: 4.2] 依「Supersedes 3.4、3.5 的原生下載路徑」改用已載入訊息，完成 Store and query verified loaded rows 與 Download a single chat in the background。以合成訊息、私有目錄、MCP 和指令列測試驗證初次建立、接續、缺漏、無儲存視窗及不搶焦點，不實測私人訊息。
- [x] 4.4 [after: 4.3] 完成「che-msg 外掛」與 Register the local che-msg plugin。用外掛啟動測試、市集資料和實際 stdio 列舉驗證，更新 README、共用規格及比較表。
