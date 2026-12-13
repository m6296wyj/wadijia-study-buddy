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
    └── focus/           # 專注小幫手（分心太久提醒）
```

## 專注小幫手

孩子停住太久、離開 app 又回來、連續亂按或連續答錯時，貓頭鷹會溫和地問「需要幫忙嗎？」，
提供「給我提示」「我還在想」「休息一下」等選項。

- **不記錄小孩**：不開鏡頭、不需要權限、不存檔、不上傳；判斷只在記憶體中，離開頁面就清除。
- 程式在 `lib/features/focus/`，門檻值（30 秒、1 分鐘、1.5 秒、連續 3 次、冷卻 2 分鐘）
  都是起始估計，需實際讓孩子試用後調整。
- 研究背景：兒童分心偵測目前沒有經驗證的標準；只回饋給孩子本人、不產生分數給大人看的做法最被接受。

## 下一步

- [ ] 建立後端 proxy，實作 `RemoteAiService`
- [ ] 語音朗讀（TTS）與語音輸入，方便還不會打字的小朋友
- [ ] 家長模式：使用時間、學習紀錄
- [ ] 隱私政策（兒童 app 上架需符合 Apple Kids Category / Google Families 規範）
