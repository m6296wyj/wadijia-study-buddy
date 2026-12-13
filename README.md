# 小小AI學堂（kids_ai_learn）

給兒童使用的 AI 學習 App，Flutter 開發，支援 iOS / Android。

## 技術棧

- Flutter 3.41 / Dart（iOS、Android）
- AI 透過 `AiService` 介面呼叫；開發階段用 `MockAiService` 假資料
- 正式版由自己的後端呼叫 AI（API key 不放在 app 裡，並在後端做兒童內容過濾）

## 快速開始

```bash
flutter pub get
flutter run                                  # 用假 AI
flutter run --dart-define-from-file=.env     # 連自己的後端
flutter test
```

## 專案結構

```
lib/
├── main.dart
├── app/                 # App 進入點、主題（大字、大按鈕）
├── core/config/         # 設定（--dart-define）
├── services/ai/         # AiService 介面與 Mock 實作
└── features/
    ├── home/            # 首頁
    ├── chat/            # 問問AI老師
    ├── quiz/            # 趣味小測驗
    ├── focus/           # 專注小幫手（分心太久提醒、鏡頭判斷）
    └── parent/          # 家長驗證與設定
```

## 專注小幫手

孩子分心太久時，貓頭鷹會溫和地問「需要幫忙嗎？」，提供「給我提示」「我還在想」「休息一下」等選項。

| 情況 | 判斷方式（起始值，需實測調整） |
|---|---|
| 停住太久 | 30 秒沒碰螢幕（答得慢的孩子自動延長為平均作答時間 × 3） |
| 沒看螢幕（鏡頭） | 臉不在畫面或頭明顯轉開 10 秒，且這段時間沒碰螢幕 |
| 看起來累了（鏡頭） | 雙眼閉上 5 秒 |
| 離開又回來 | 切出 app 超過 1 分鐘 |
| 亂按／卡關 | 連續 3 題 1.5 秒內答錯／連續答錯 3 題 |

兩次提醒至少間隔 2 分鐘；按「我還在想」等待時間加倍。

### 鏡頭與隱私

- 使用 Google ML Kit 臉部偵測，**在手機上即時分析，不拍照、不錄影、不存檔、不上傳、不做身分辨識**。
- 第一次開啟 app 會請家長決定是否開啟，開啟需通過家長驗證；之後可在首頁右上角「家長設定」更改。
- 使用時畫面右上角顯示鏡頭提示；鏡頭權限被拒時自動改用觸控判斷。
- Android 已移除相機套件預設的錄音與儲存權限。
- 只記住家長的選擇（開或關），不記錄任何孩子的資料。
- 鏡頭只看頭的角度，不是精準視線追蹤；孩子思考時移開視線是正常的，所以有碰螢幕就視為專心。
- 需要 iOS 15.5 以上。iOS 模擬器沒有鏡頭，鏡頭功能要用實機測試。

程式在 `lib/features/focus/`（判斷邏輯）、`lib/features/focus/camera/`（鏡頭）、`lib/features/parent/`（家長同意）。

## 下一步

- [ ] 建立後端 proxy，實作 `RemoteAiService`
- [ ] 語音朗讀（TTS）與語音輸入，方便還不會打字的小朋友
- [ ] 家長模式：使用時間、學習紀錄
- [ ] 隱私政策（兒童 app 上架需符合 Apple Kids Category / Google Families 規範）
