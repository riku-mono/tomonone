# CLAUDE.md

Tomonone: Mac の音を 2 台以上の出力デバイスで同時に鳴らすメニューバーアプリ（macOS 27 / Swift 6 / SwiftUI）。名前は「共の音（ね）」から。

**最初に [HANDOFF.md](HANDOFF.md) を読む。** 現在の状態と次の作業がある。段階が進んだら HANDOFF.md を更新する。

- [SPEC.md](SPEC.md) — 機能と技術設計
- [DESIGN.md](DESIGN.md) — 画面、操作、見た目。UI を変える前に必ず読む
- [COMPETITORS.md](COMPETITORS.md) — 競合調査

## 構成とビルド

- `Tomonone/{App,Core,Audio,UI,Resources}`、`TomononeTests/`。`Core` は Core Audio に依存しない。リアルタイム処理は `Audio/Realtime.c`
- `project.pbxproj` はファイルシステム同期グループなので、ファイルを置けばターゲットに入る
- `scripts/test.sh` — ビルドとテスト。アプリは `build/DerivedData.noindex/Build/Products/Debug/Tomonone.app`
- `Tomonone --check` — 実機で開始・作り直し・停止を確かめる（Debug のみ。約 7 秒、追加したデバイスは 2% で鳴る）。`open -n --stdout <ファイル> … --args --check` で起動する
- `scripts/strings.py` — 直前のビルドで使った文言とカタログを比べる（漏れ、余り、訳なし）
- `Tomonone --snapshot <フォルダ> -AppleLanguages '(ja)'` — 全状態の画面を PNG に書き出す（Debug のみ。ガラスは写らない）
- 署名は `Local.xcconfig`（コミットしない）。なければアドホックになり、ビルドのたびに許可を求められる
- 使用中の途切れの記録: `log show --last 1h --predicate 'subsystem == "me.riku-mono.Tomonone"'`（1 分ごと）

## 守ること

### 音の安全
- 利用者の耳と再生環境を守る。開始時と経路の作り直しでは音量を絞ってから上げる。割合が不明なときに 100% で鳴らさない
- 失敗したら必ず通常の再生に戻す。macOS の既定の出力は変更しない
- リアルタイム処理の中では、メモリ確保、ロック、ログ出力、Swift の並行処理を使わない
- 利用者が Audio MIDI 設定で作った装置には触らない

### UI
- 品質の基準は DESIGN.md の「完成の判定」。動くだけでは完了にしない
- 余白・角丸・時間などの値は `DesignTokens.swift` に集め、画面に直接書かない
- 新しい状態を足したら、プレビューも足す

### コード
- 既定のアクター分離は `MainActor`。音声処理はそこから切り離す
- `MixModel` と `SessionController` は Core Audio に依存させず、Swift Testing でテストする
- Bundle ID は `me.riku-mono.*`

### 文言
- ソース言語は英語。日本語訳を `Localizable.xcstrings` に入れ、両方を 100% にする
- 文言の調子は DESIGN.md 7 章

## 作業環境

- 画面キャプチャとアクセシビリティの権限がない前提で進める（`../wifi-pulse` での記録）。見た目、操作感、音の確認は利用者に頼み、確認できていないことは「未確認」と報告する
- ビルド先は `build/DerivedData.noindex`（Spotlight に開発版が並ぶのを防ぐ）

## 進め方

- main に直接コミットせず、ブランチ → PR（形は `.github/pull_request_template.md`）。PR は日本語、コミットメッセージは英語
- 公開を前提にする（手順は HANDOFF.md）。機器のシリアル番号を含む UID、メールアドレス、個人のパスをコミットしない
- README は英語が既定で、日本語は `README.ja.md`。内容を変えたら両方を直す
