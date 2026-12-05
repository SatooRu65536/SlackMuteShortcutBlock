# SlackMuteShortcutBlock

Slack のハドル中だけ、`⌘⇧Space` が Slack に届かないようにする macOS メニューバーアプリです。
Raycast など、`⌘⇧Space` を別の用途に使っている人向けです。

## 動作

- Slack のハドル中に `⌘⇧Space` を押しても、Slack のミュート切り替えが発生しません。
- 代わりに Raycast を開閉します (開いていなければ開き、開いていれば閉じる)。メニューでオフにできます。
- ハドル中以外は何もしません。Raycast 自身のホットキーがそのまま働きます。
- メニューバーのアイコンはハドル中だけ表示されます。ただしイベントタップが動いていない間 (権限不足など) は常に表示されます。

## 仕組み

- `CGEventTap` (HID 層) で `⌘⇧Space` を検知し、ハドル中は破棄します。
- ハドル中かどうかは、Slack の音声入出力が動作中か (CoreAudio のプロセス情報)、またはウィンドウタイトルに「Huddle / ハドル」を含むかで判定します。1 秒ごとに更新します。
- Raycast が最前面のときに押された場合は、直前に使っていたアプリへ戻して Raycast を閉じます。

## 必要な環境と権限

- macOS (Xcode でビルド)
- App Sandbox はオフです (イベントタップに必要)。
- システム設定の「プライバシーとセキュリティ」で、次の 2 つを許可します。
  - アクセシビリティ
  - 入力監視

## ビルドとインストール

```sh
xcodebuild -project SlackMuteShortcutBlock.xcodeproj \
  -scheme SlackMuteShortcutBlock -configuration Release build
```

できあがった `SlackMuteShortcutBlock.app` を `/Applications` に置き、上の 2 つの権限を `/Applications` のアプリに対して許可します。
ログイン時に自動起動するには「一般 → ログイン項目」に追加します。

署名には開発用証明書を使います (`DEVELOPMENT_TEAM` は自分のものに変更してください)。
アドホック署名だとビルドのたびに署名が変わり、権限が無効になります。

## 注意点

- ハドル以外のときはメニューバーにアイコンが出ないため、終了はハドル中のメニュー、またはアクティビティモニタから行います。
- Slack が通知音などで音声を使っている間も、ハドル中と判定されることがあります。
- Raycast の「フォーカスを失ったら閉じる」設定が前提です。
