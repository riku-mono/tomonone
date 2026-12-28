<p align="center"><img src="docs/design/icon.png" width="128" alt=""></p>

<h1 align="center">Tomonone</h1>

<p align="center">Mac の音を、いくつものデバイスで同時に。音量はそれぞれに。</p>

<p align="center"><a href="README.md">English</a> · <strong>日本語</strong></p>

> [!NOTE]
> 開発の初期段階です。有線 2 台での再生は動きます。Bluetooth、モニター、長時間の再生は未確認です。

<p align="center"><img src="docs/design/1-panel.png" width="600" alt="画面案: 全体音量のバーと 3 台のデバイスが並ぶメニューバーのパネル"></p>

*偽のデータで描いた画面案です。*

## できること

- 内蔵、USB、HDMI / DisplayPort、Bluetooth の 2 台以上で同時に鳴らす
- 組み合わせをプリセットとして保存し、ショートカット App からも操作する
- いつもの音量キーで全体の音量を変えても、デバイス間のバランスを保つ
- Bluetooth スピーカーなど、遅れて聞こえるデバイスとのずれを合わせる
- Mac の音の設定に何も残さない

「システム音声の録音」の許可が必要です。音は保存も送信もせず、マイクも使いません（[詳細](SECURITY.md)）。

## 分かっている制限

- 多くの HDMI モニターのように Mac の出力が音量を持たない場合、音量キーは効きません。Tomonone の音量バーを使ってください。
- 再生とマイクが 1 つのデバイスになっているヘッドセットは、使えないことがあります。
- 配布版はまだありません。ソースからビルドしてください。

## ビルドと実行

macOS 27 と Xcode 27 が必要です。`Tomonone.xcodeproj` を開いて ⌘R、テストは `scripts/test.sh`。
`Local.xcconfig` を作らなければアドホック署名になります（[Signing.xcconfig](Signing.xcconfig) を参照）。

## 試作

コード署名用の証明書が必要です（`SIGN_IDENTITY` で指定。既定は "Apple Development"）。

```bash
spikes/d0/build.sh && open build/d0.noindex/D0Prototype.app   # UI の試作。音は出ない
spikes/m0/build.sh && open build/m0.noindex/M0Probe.app       # 音の技術検証。実際に音が出る
```

設計: [SPEC.md](SPEC.md) / [DESIGN.md](DESIGN.md) / [M0 の結果](docs/m0-results.md)

## 参加とライセンス

[CONTRIBUTING.md](CONTRIBUTING.md) をご覧ください。脆弱性は [SECURITY.md](SECURITY.md) の方法で報告してください。
[MIT License](LICENSE)。
