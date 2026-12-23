## 1. 座標

- [x] 1.1 send_location accepts any JSON number as a coordinate：整數、`25.0` 形式與小數座標都送到 Telegram；以 `SendLocationToolTests.testWholeAndFractionalCoordinatesAreSent`（標記 `whole and fractional coordinates`，參數由 JSON 經 `JSONDecoder` 解出）驗證
- [x] 1.2 [after: 1.1] 缺少的座標與不是 JSON 數字的座標被拒絕，而且沒有請求；以 `SendLocationToolTests.testACoordinateThatIsNotANumberIsRefused`（標記 `missing, string, boolean and null coordinates`）驗證

## 2. 文件

- [x] 2.1 [after: 1.1] CHANGELOG 的 Unreleased 說明整數座標不再被拒絕；以內容審閱驗證
