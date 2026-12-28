# iPad 第7世代の検証手順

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
.\Start-Orchard.ps1 -Target $Pi -Action Install -PiManifest /home/pi/build/index.json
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
