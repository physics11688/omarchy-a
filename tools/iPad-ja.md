# iPad 第7世代の検証手順

## インストール前の確認

Apple の[機種一覧](https://support.apple.com/ja-jp/108043)で背面のモデル番号を確認してください。第7世代の Wi-Fi は A2197、Cellular は A2200 または A2198 です。[Windows の Apple デバイスでバックアップ](https://support.apple.com/ja-jp/108967)し、日時を確認してから作業します。[初期化による復元](https://support.apple.com/ja-jp/118107)はデータを消去します。Linux の領域や起動環境の復旧は保証されません。

[Apple の仕様](https://support.apple.com/ja-jp/111911)にある H.264 対応は Linux でのハードウェア再生を保証しません。Apple の[使用温度](https://support.apple.com/ja-jp/118431)は周囲の気温 0〜35 ℃です。内部センサーの警告値には使っていません。

## Windows 操作画面

GitHub CLI と OpenSSH を用意し、下記のログイン後に `tools/windows/Orchard.cmd` を開きます。実行が組織のポリシーで制限されている場合は管理者に確認してください。接続確認、Pi の準備、ビルド、転送、起動、インストールの結果が別の PowerShell 画面に表示されます。ビルドと転送を行う場合は最初から転送ボタンを選びます。起動時は Pi に USB 接続し、DFU から起動します。[完全に電源を切るたびに外部ホストが必要です](../docs/how-it-works.md)。

## 端末の状態と更新

- 端末のターミナルで `omarchy-tablet-health` を実行すると、空きメモリ、圧縮スワップ、空き容量、温度、電池、接続中の無線リンク、対応する動画ドライバーが確認できます。取得できない計測項目は省略または unknown です。
- ログイン中は起動時と5分ごとに確認します。利用可能メモリ10%未満、空き容量1 GiB未満、カーネル報告の温度制御しきい値到達が通知対象です。メモリと容量の値は本プロジェクトの目安です。アプリの強制終了や自動削除はしません。放電中の残量10%以下の警告は別に動作します。
- `omarchy-tablet-health --resume` を起動し、手動でスリープして数秒後に復帰します。Wi-Fi リンクの復帰を最長30秒確認します。インターネット疎通とタッチ反応は別途確認してください。
- 手動ビルドの `recovery` フォルダーを Windows に保管してください。通常更新で独自修正が置き換わる可能性があります。自分の信頼するビルドから保存したフォルダーと `tools/restore-desktop.py` を端末に移して `python3 restore-desktop.py ./recovery` で整合性を確認します。照合は破損検出用で、配布元の真正性は証明しません。復元する場合のみ末尾に `--restore` を追加し、対象を確認して RESTORE を入力します。依存関係や署名の警告は無視しないでください。対象は omarchy-a パッケージだけです。カーネル、移行済み設定、個人データは戻りません。

## Windows から修正版をビルドする

新規ビルドでは GitHub 上の `main` の最新版を使用します。PC 内だけの変更は含まれません。ビルドだけなら Pi は不要です。Windows の PowerShell でこのブランチの `tools/windows` を開き、GitHub CLI でログインします。フォークの Actions が無効なら GitHub の Actions タブから有効にしてください。実行にはワークフローの起動権限が必要です。

```powershell
gh auth login
.\Build-Orchard.ps1
```

GitHub Actions の ARM64 ランナーがビルドします。完了後、現在のフォルダーに `orchard-arm64-実行ID` ができます。スクリプトは公開や端末の書き込みを行いません。実行中に PowerShell を閉じた場合は `.\Build-Orchard.ps1 -RunId 123456789` の数字を表示済みの実行 ID に置き換えて再開します。保存期間は2日です。同名フォルダーがあれば上書きしません。

Pi への転送も行う場合は、最初から `.\Build-Orchard.ps1 -Target pi@raspberrypi.local` を使います。転送先は Pi のホーム配下に新規作成されます。表示された Install コマンドは、次の接続確認とバックアップを済ませてから実行します。

## Windows から Raspberry Pi 経由で起動する

Windows の OpenSSH クライアントから、64ビット Linux の Pi 4B に SSH 接続します。iPad はデータ転送対応の USB-A → Lightning ケーブルで Pi につなぎます。Windows に直接つないだ端末には書き込めません。Pi には curl とインターネット接続、SSH ログインが必要です。初回は接続先のホスト鍵を確認してください。

このブランチの tools/windows に移動し、Pi のユーザー名とホスト名を置き換えます。

```powershell
$Pi = 'pi@raspberrypi.local'
.\Start-Orchard.ps1 -Target $Pi
```

既定はホストと USB の確認です。Apple 機器一覧が空なら接続を確認します。lsusb がない場合は一覧を省略します。Orchard が入っていれば doctor を実行します。

必要な場合のみ、次のコマンドで公式 GitHub Releases の最新版インストーラーをダウンロードし、Pi 上で CLI をセットアップします。

```powershell
.\Start-Orchard.ps1 -Target $Pi -Action Setup
```

**ストレージの変更にはデータを失う危険があります。** 先にバックアップを取り、電源と SSH を安定させてください。次のコマンドは INSTALL と入力してから公式の対話式インストーラーを開きます。機種と容量が合っていることを確認してください。自動で容量を指定する処理はありません。

```powershell
.\Start-Orchard.ps1 -Target $Pi -Action Install
```

上の既定の配布元は公式 omarchy-a です。このブランチの変更は含まれません。独自ビルドには Orchard のビルド環境が別途必要です。生成したリリース一式を相対配置ごと Pi に置いてから、実際のインデックスまたはマニフェストを指定します。下のパスは例です。空白のない英数字の絶対パスを使用します。

```powershell
.\Start-Orchard.ps1 -Target $Pi -Action Install -PiManifest /home/pi/build/release.toml
```

インストール済みの端末を起動する場合は以下を使用します。

```powershell
.\Start-Orchard.ps1 -Target $Pi -Action Launch
```

[公式インストール仕様](https://github.com/OrchardLinux/tools/blob/main/docs/install.md)

## タッチと動画

ipad-check.html を保存してブラウザで開きます。ネットワーク通信はありません。同じ向き、明るさ、電源状態で前後を比較します。20回以上のタップと8秒の自動スクロールを別々に測定します。表示する値はブラウザ内のタイミングです。画面の発光までを測るには外部カメラが必要です。

YouTube は Firefox で同じ動画の同じ区間を使い、720p30、1080p30、1080p60 の順で確認します。画質切り替え直後を避け、詳細統計の Codecs、Current / Optimal Res、Buffer Health、Dropped Frames を開始時と60秒後に記録します。区間のコマ落ち率は落ちたフレームの増分を全フレームの増分で割ります。avc1 は H.264 を示します。ハードウェア利用の証明にはならないので about:support のデコード情報も確認します。元の映像が30 fpsなら60 fpsの比較はできません。

## 日本語

デスクトップのターミナルで Fcitx 5 と Mozc、使用アプリの GTK/Qt 入力モジュール、日本語フォントを用意し、現在のグループに Mozc を追加します。omarchy-japanese で Mozc を選択し、omarchy-japanese kate のようにインストール済みのエディターを指定すると入力用の環境変数を子プロセスに渡します。既存のアプリプロセスには反映されません。PIN 画面の環境変数は変更しません。

## 開発用テスト

Linux 上で qemu-aarch64、Python 3、静的リンク対応の ARM64 クロスコンパイラを用意し、リポジトリのルートから実行します。Zig を使用する場合は2行目が代替コマンドです。

```bash
bash tools/test-arm64.sh
CC="zig cc -target aarch64-linux-musl" bash tools/test-arm64.sh
```

Qt のコールバック検証は PySide6-Essentials を用意して python3 tools/test-lock-activity.py で実行します。QEMU ユーザーモードでの試験は電源・キーボードのロジックを対象とします。iPad のカーネル、GPU、実際のスリープや USB 接続は対象外です。

## YouTube 再生中に測る

このブランチの tools/youtube-check ディレクトリをまとめて保存します。Firefox の about:debugging#/runtime/this-firefox で「一時的なアドオンを読み込む」から manifest.json を選びます。再起動後は再読み込みが必要です。

1. YouTube を開き、動画と画質を選んでから拡張機能の「iPad Linux 動画チェック」を押します。実行のたびに表示と終了が切り替わります。
2. 再生が安定したら「再計測」を押し、同じ画質と速度で60秒間のコマ落ち率と先読み秒数を確認します。
3. 「背景を隠す」を押して同じ区間を比較します。背景要素が見つからなければ「背景なし」になります。表示を隠すだけで、処理負荷が下がる保証はありません。「閉じる」で元に戻ります。

表示推定 fps は動画の総フレーム増分から落ちた枚数を引き、経過秒数で割った値です。画面のリフレッシュレートや光学測定値とは異なります。シーク、画質の解像度変更、再生速度変更、一時停止、動画変更、タブ切り替えで区間をリセットします。計測値は外部に送信しません。ブラウザ内の集計部分は node tools/test-youtube-check.cjs でオフライン検証できます。

## ソフトキーボードの起動時間を測る

Linux 上で python3 tools/bench-keyboard.py を実行します。既存バイナリとの比較は --binary にそのパスを指定します。各試行では一時ディレクトリの模擬キーボードを使い、新規プロセスの表示要求から状態ファイルの応答までを測ります。文字入力中の遅延や実画面の描画時間は含みません。

## アプリストア

このブランチからビルドした ARM64 版には GNOME Software、Flatpak、GTK ポータルを含めます。公式イメージや過去のビルドに、このブランチの変更が自動で入ることはありません。

| メニュー | 用途 |
| --- | --- |
| Install → App Store | アプリを検索し、詳細・権限・サイズを確認してインストール |
| Remove → App Store | インストール済みのアプリを選択して削除 |
| Update → App Store | アプリとランタイムを更新 |
| Install → Package | 既存の Arch Linux ARM パッケージを検索 |
| Update → Omarchy | OS とデスクトップを更新 |

初回のアプリ一覧取得にはネット接続が必要です。ARM64 向けに公開されたアプリが対象です。初回は共通ランタイムの分も容量を使います。空き容量はターミナルで df -h / から確認できます。

ホーム画面で Flatpak アプリの削除を選ぶと、ストアの詳細画面を開きます。削除は詳細画面で確定します。同じアプリをシステム用とユーザー用の両方に入れた場合は、削除するインストール先を確認してください。

### 一覧が空の場合

ソースを取得済みなら、リポジトリ直下で `bash tools/check-flathub.sh` を実行します。一時ディレクトリに同梱設定を読み込み、ARM64 アプリの取得件数を表示します。既存の登録先やキャッシュは変更しません。証明書エラーの場合は日時とシステムの信頼済み CA を確認してください。

ターミナルで次を実行し、flathub と URL があるか確認します。

```bash
flatpak remotes --show-details
flatpak --default-arch
```

Flathub の設定ファイルは公式の https://dl.flathub.org/repo/flathub.flatpakrepo を同梱しています。既存の設定や過去に削除したリポジトリは自動で上書きしません。flathub が未登録で、個人用に追加したい場合のみ次を実行します。

```bash
flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
```

接続エラーが出る場合は端末の日時とネットワークを確認します。インストール済みのアイコンが出ない場合は、一度デスクトップからログアウトして入り直してください。
