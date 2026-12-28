# 競合調査

調査日: 2026-12-28。各製品の公式ページ・README の記載だけに基づく。実際に動かしての確認はしていない。
「記載なし」は「機能がない」という意味ではない。

## 結論

- 欲しい機能の大半は、すでに **Tutti** と **audio-hub** にある。機能の有無だけでは差がつかない
- 複数出力・個別音量・遅延補正を行う新しめのアプリは、macOS 標準の複数出力装置ではなく、**システム音声を取り込んで各デバイスへ流す方式**（プロセスタップ）が目立つ
- Bluetooth の遅延は、audio-hub と two-speakers がマイクで実測している。audio-hub は、macOS への申告値が約 95ms、実測が約 200ms だった例を挙げている

## 直接の競合（複数デバイスで同時再生）

| 製品 | 台数 | 個別音量 | 全体音量で比率を維持 | 音量キー | 遅延補正 | 価格 |
|---|---|---|---|---|---|---|
| [Tutti](https://github.com/BarryBarrywu/tutti) | 複数 | ○ | 記載なし | ○（27.3 以降は権限不要） | マイク測定 + 1ms 単位の微調整（有料版） | 無料版あり / $19.99 買い切り |
| [audio-hub](https://github.com/anton-trautman/audio-hub) | 複数 | ○ | ○ | ○ | 手動 0〜1000ms + マイク測定 | 無料（ライセンス表記なし） |
| [TuningMac](https://tuningmac.com/multi-output-audio-mac) | 主出力 + 最大 16 | ○ | 記載なし | 同時再生中は記載なし | 手動 5ms 単位 + マイク測定（beta） | $5（先着）、以後 $14 |
| [SynchCast](https://synchcast.app/) | 複数 | ○ | 記載なし | 記載なし | 手動。Mac 版は beta | $15.99、2027-01-01 から $29.99 |
| [RoomSync](https://getroomsync.com/) | 無料は追加 1 台 | ○ | 記載なし | 記載なし | マイク測定 + 手動 | 無料版あり / $15 / 年 |
| [two-speakers](https://github.com/matthiashippe/two-speakers) | Bluetooth 2 台のみ | 記載なし | 記載なし | 記載なし | 毎回マイクで自動測定 | 無料（MIT） |
| [SoundSource](https://rogueamoeba.com/soundsource/) | 複数（Easy Device Groups） | 記載なし | 記載なし | ○（権限不要） | 記載なし | 有料・試用あり（価格の記載なし） |
| [MACA](https://apps.apple.com/app/id6759258773) | 1 アプリを最大 4 台へ | 記載なし | 記載なし | 任意のショートカット | 記載なし | $23.99 買い切りなど |
| [FineTune](https://github.com/ronitsingh10/finetune) | 複数 | 同時再生中は記載なし | 記載なし | ○（既定の出力） | 記載なし | 無料（GPL-3.0） |
| [MultiSoundChanger](https://github.com/rlxone/MultiSoundChanger) | 自分で作った装置 | ○ | 記載なし | ○ | 記載なし | 無料（Apache-2.0） |

## 周辺の製品

| 製品 | 位置づけ |
|---|---|
| [Airfoil](https://rogueamoeba.com/airfoil/mac/) | AirPlay・Chromecast・Sonos などネットワーク再生が中心 |
| [eqMac](https://eqmac.app/) | イコライザーが中心。複数出力装置は出力先として使える |
| [Sound Control](https://apps.apple.com/app/id6473855293) | アプリ別音量が中心。HDMI / DisplayPort 用のソフトウェア音量あり |
| [Background Music](https://github.com/kyleneideck/BackgroundMusic) | アプリ別音量。仮想ドライバー方式 |
| [audiolane](https://github.com/winner14/audiolane) | アプリごとに出力先を分ける。1 つの音を複数へ流す機能は記載なし |
| [display-volume](https://github.com/davidleora/display-volume) | モニター 1 台のソフトウェア音量 |

## macOS 27 への対応

対応に触れているのは、SoundSource（15〜27）、Airfoil（14.4〜27）、MACA（27 対応と記載）、audio-hub（27.2 で試験）、Tutti（27.3 の音量キーに言及）。他は明記がない。

## 仕様に取り入れること

1. 標準の複数出力装置ではなくプロセスタップ方式にする（個別の遅延、モニターの音量、後始末の問題をまとめて扱える）
2. 全体音量を macOS の音量に連動させ、各デバイスはその割合で持つ（audio-hub）
3. Bluetooth の遅延は申告値を信用せず、手動調整と実測で合わせる（audio-hub）
4. 失敗時は通常の再生に戻す（TuningMac）

## 自作する意味

次のいずれかが目的なら自作する価値がある。

- 有線を主とする「つないだら前回どおり」の体験に絞り、多機能アプリより単純にしたい
- コードを自分で管理し、macOS の更新に自分で対応したい
- 作ること自体が目的

いずれでもなければ、Tutti の無料版か audio-hub を使うほうが早い。

audio-hub はライセンス表記がないため、コードは流用しない。two-speakers（MIT）は著作権表示を残せば流用できる。

## 確認できなかったこと

- Halo: リポジトリが 404
- MacRumors の Tutti スレッド（利用者の声）: 403
- 各製品の音質、安定性、実際の同期精度
