# 哇底家（kids_ai_learn）

給兒童使用的讀書小幫手 App：寫紙本作業時用鏡頭陪讀，分心太久用語音提醒。Flutter 開發，支援 iOS / Android，全程離線，不存任何影像。

## 技術棧

- Flutter 3.47.9 / Dart（iOS、Android）。MediaPipe 需要 3.47 以上；這台 Mac 另外裝在 `~/development/flutter-3.47.9`，Homebrew 的 flutter 不動
- 前鏡頭 + Google MediaPipe Face Landmarker（`mediapipe_vision`，在裝置上判斷，不上傳）；開不起來時退回 ML Kit。模型清單在 `pubspec.yaml` 的 `hooks`，改了要跑 `dart run mediapipe_core:bundle_models`
- 語音提醒是預先錄好的 mp3（離線播放）

## 快速開始

```bash
flutter pub get
flutter run
flutter test
```

## 專案結構

```
lib/
├── main.dart
├── app/                 # App 進入點、主題（大字、大按鈕）
├── core/widgets/        # 共用元件（讀書中螢幕不關閉）
├── services/voice/      # 語音提醒播放
└── features/
    ├── home/            # 首頁
    ├── focus/camera/    # 鏡頭與臉部判斷
    ├── parent/          # 家長驗證與設定
    └── study/           # 讀書小幫手（紙本作業陪讀）
```

## 讀書小幫手（寫紙本作業時）

平板立在書桌前，孩子寫紙本作業、看書時不用碰平板，鏡頭全程看著，分心太久就用語音提醒。

1. 首頁「讀書小幫手」→ 擺好平板（畫面顯示 ✅ 看得到你），選 15／25／40 分鐘 → 開始。
2. 讀書中螢幕不會自動關閉，鏡頭畫面一直顯示在右上角。
3. 結束時顯示「你專心了幾分鐘」。
4. 家長在「家長設定 → 讀書紀錄」可以看每一次的時間軸（每分鐘專心／分心／休息）、提醒次數和一句大概方向的說明。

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

目前用自架 GPU 語音合成 API 的「粟01」，語速 0.9。
改台詞後重錄（需與 GPU 主機在同一個區網，不需要金鑰）：

```bash
VOICE=粟01 SPEED=0.9 ./tool/generate_voice_gpu.sh --force
./tool/generate_voice_gpu.sh --list        # 看所有聲音
```

不在區網時可設定 `TTS_BASE`（對外網址）與 `TTS_API_KEY` 後使用，見 `autoVideo/docs/語音合成API_使用說明.md`。
其他備案：`./tool/generate_voice_edge.sh`（Edge TTS，免金鑰）、`./tool/generate_voice.sh`（生活網配音 API）。

## 鏡頭與隱私

- 使用 Google MediaPipe 臉部偵測（備援：ML Kit），**在裝置上即時分析，不拍照、不錄影、不存影像、不上傳、不做身分辨識**。
- 第一次開啟 app 會請家長決定是否開啟，開啟需通過家長驗證；之後可在首頁右上角「家長設定」更改。
- 使用時畫面右上角顯示鏡頭畫面。
- Android 已移除相機套件預設的錄音與儲存權限。
- 只記住家長的選擇，以及給家長看的讀書紀錄：每次的開始時間、每分鐘的狀態種類、提醒次數。只存在這台裝置、不上傳，最多保留 100 次，家長可以全部刪除。
- **測試模式**（家長設定 → 測試模式，預設關閉，需家長同意）：讀書時記錄每張畫面的數字（頭的角度、眼睛開合、臉的位置、判斷結果），提醒播出時存一張約 160 像素的小縮圖。只存在裝置，由家長匯出 zip（AirDrop）後分析，可全部刪除。用來調整誤判，正式上架前要拿掉。
- 鏡頭只看頭的角度，不是精準視線追蹤；低頭寫字視為專心。
- 需要 iOS 15.5 以上。iOS 模擬器沒有鏡頭，鏡頭功能要用實機測試。

程式在 `lib/features/study/`（判斷邏輯）、`lib/features/focus/camera/`（鏡頭）、`lib/features/parent/`（家長同意）。

## 下一步

- [ ] 家長模式：使用時間、學習紀錄
- [ ] 隱私政策（兒童 app 上架需符合 Apple Kids Category / Google Families 規範）
