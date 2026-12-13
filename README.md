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
    ├── parent/          # 家長驗證與設定
    └── study/           # 讀書小幫手（紙本作業陪讀）
```

## 讀書小幫手（寫紙本作業時）

平板立在書桌前，孩子寫紙本作業、看書時不用碰平板，鏡頭全程看著，分心太久就用語音提醒。

1. 首頁「讀書小幫手」→ 擺好平板（畫面顯示 ✅ 看得到你），選 15／25／40 分鐘 → 開始。
2. 讀書中螢幕不會自動關閉，鏡頭畫面一直顯示在右上角。
3. 結束時顯示「你專心了幾分鐘」（只在畫面上，不存檔）。

| 情況 | 判斷（起始值，需實測調整） | 語音 |
|---|---|---|
| 低頭寫字 | 不算分心 | — |
| 頭轉向旁邊 | 左右轉超過 40 度持續 15 秒 | 我們回來專心寫作業吧！ |
| 看不到人 | 30 秒（低頭時偶爾會偵測不到臉，所以設長一點） | 你去哪裡了呢？要回來繼續寫作業喔！ |
| 眼睛閉著 | 10 秒 | 是不是有點累了？伸個懶腰，再繼續加油！ |
| 提醒後沒回來 | 每 45 秒再提醒，最多 2 次，之後安靜等待 | 小幫手還在等你喔，快回來吧！ |
| 提醒後回來 | 專心 3 秒 | 太棒了，繼續加油！ |

### 語音檔

台詞在 `assets/voice/lines.tsv`，語音檔 `assets/voice/*.mp3` 已打包進 app（播放時離線）。
目前用 Edge TTS 曉臻（溫暖大姊姊）、語速 -10%、音調 +3Hz。改台詞後重錄：

```bash
./tool/generate_voice_edge.sh --force                                   # 曉臻
VOICE=zh-TW-HsiaoYuNeural ./tool/generate_voice_edge.sh --force          # 曉雨（年輕童趣）
```

需要 `pip install edge-tts`（舊版會被微軟拒絕連線，請用 7.4 以上）。
也可改用自架 GPU 語音合成 API（台灣國語主播，說明見 `autoVideo/docs/語音合成API_使用說明.md`）：
設定 `TTS_API_KEY`（與重啟後的 `TTS_BASE`）後執行 `./tool/generate_voice_gpu.sh --list` 看主播，
再 `VOICE=<主播> ./tool/generate_voice_gpu.sh --force` 重錄。
或用生活網配音 API：設定 `VOICE_API_KEY` 後執行 `./tool/generate_voice.sh`。
缺少的語音檔會改用手機內建語音朗讀。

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
