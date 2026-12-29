# Omarchy A 日本語版

使わなくなった iPad や iPhone を、Linux パソコンとして生き返らせます。[Omarchy](https://omarchy.org/) のデスクトップをタッチ操作向けに作り直した [Omarchy A](https://github.com/OrchardLinux/omarchy-a) のフォークで、日本語表示と Windows からのインストールに対応しています。

![ホーム画面（エミュレーターで撮影）](docs/images/home.jpg)

> [!WARNING]
> **端末のデータが消えることがあります。** 必ず先にバックアップしてください。Windows から iPad へのインストールは、実機ではまだ確認できていません。まずは iPad の中身を変えない「お試し」から始めてください。

## 用意するもの

- 対応する iPad・iPhone（[下の一覧](#対応機種)）と、画面ロックのパスコード
- Windows 11 のパソコンと、約 10 GB の空き容量
- **USB-A → Lightning のケーブル**（データ通信対応のもの）。Apple 純正の USB-C → Lightning ケーブルは使えません
- 1時間ほどの時間

## Windows でインストールする

### 1. 準備を始める

iPad をパソコンにつなぎ、ロックを解除して「このコンピュータを信頼」を選びます。次に、スタートメニューで「PowerShell」を探して開き、次の1行を貼り付けて Enter を押します。

```powershell
irm https://raw.githubusercontent.com/physics11688/omarchy-a/main/tools/windows/install.ps1 | iex
```

必要なもの（WSL2、usbipd-win、Orchard）が自動で入ります。

- 「変更を許可しますか？」と出たら「はい」を選びます。
- 再起動を求められたら、再起動してから同じ1行をもう一度実行します。
- **`INSTALL` と入力するよう言われたら、まだ入力せずに Enter だけを押します。** 準備だけが終わり、iPad は変わりません。

### 2. まず試す（iPad の中身は変わりません）

エクスプローラーのアドレス欄に `%LOCALAPPDATA%\OmarchyA` と入力し、`Orchard.cmd` を開きます。**「お試し（iPad は変更なし）」** を押し、画面の案内に従います。

途中で、ボタンを決まった順に押して「DFU モード」という状態にします。タイミングは画面に表示されます。失敗しても、やり直せます。

お試しはパソコン上のファイルから動くため、使う間はケーブルが必要で、動きも遅くなります。画面やタッチが動くかの確認に使ってください。

### 3. 本番のインストール

1. お試しで作ったデータを残すなら **「データをこの PC に保存」** を押します。
2. **Wi-Fi の名前とパスワード**を入力します。起動すると自動でつながります。空欄にして、後から端末で設定することもできます。
3. **「インストール」** を押し、`INSTALL` と入力します。
4. iPadOS を残すか、どれだけの容量を使うかを、画面で選びます。
5. パスワードと、画面ロック用の6桁の PIN を決めます。
6. 端末が起動して「Wi-Fi を登録しました」と出るまで、ケーブルをつないだままにします。
7. 保存したデータがあれば **「保存したデータを戻す」** を押します。

### 4. 電源を入れ直すとき

「再起動」は、端末だけでできます。

電源を完全に切った後は、パソコンにつないで **「端末を起動」** を押す必要があります。古い iPad の仕組みによる制限です。普段はスリープで使うと手間がかかりません。

### うまくいかないとき

| 症状 | 試すこと |
| --- | --- |
| iPad が見つからない | ロックを解除して「信頼」を選び直す。別の USB ポートやケーブルを使う。iTunes を閉じる |
| WSL の環境を作れない | Windows を再起動する。BIOS/UEFI で仮想化（VT-x / AMD-V）を有効にする |
| DFU モードの後で止まる | iPad をパソコン本体の USB-A ポートに直接つなぎ、もう一度試す |
| Wi-Fi につながらない | USB でつないだまま、Wi-Fi の名前とパスワードを確認して「Wi-Fi だけ登録」を押す |
| 動きがカクカクする | iPad のターミナルで `omarchy-tablet-health` を実行し、「描画」の行を見る |

詳しい説明は [Windows と iPad の手順書](tools/iPad-ja.md)、それ以外の問題は[トラブル対処（英語）](docs/troubleshooting.md)にあります。

## Mac・Linux でインストールする

ターミナルで次を実行します。

```sh
curl -fsSL https://github.com/OrchardLinux/omarchy-a/releases/latest/download/install.sh | sh
```

## どの版が入る？

**Windows** の手順では、このリポジトリで自動ビルドした**日本語版の最新**が入ります。公式版にするには、ウィンドウの「公式版を入れる」にチェックを付けます。

次の場合は**公式版**になります。

- Mac・Linux の手順を使ったとき。日本語版を入れるには、`orchard install https://github.com/physics11688/omarchy-a/releases/download/dev-日付.時刻/index.toml` を実行します（日付と時刻は[リリース一覧](https://github.com/physics11688/omarchy-a/releases)にあります）。
- iPad mini 1、iPhone 5 などの32ビット機種。日本語版はまだないので、「公式版を入れる」を選びます。

端末で「アップデート → Omarchy」を行うと、公式版に置き換わることがあります。

## 公式版との違い

- 画面とメニューの初期設定が日本語（設定 → 一般 → 言語で変更できます）
- 日本語入力（右上の「A」を押すと「あ」に切り替わります）
- 明るい色のアイコン「Pop」
- Wi-Fi をインストール前に入力
- Windows からのインストール、お試し、データの保存と復元
- 外からの接続を断るファイアウォール
- 待機中の無駄な処理を減らし、電池と動作への負担を軽減
- アプリストア（GNOME Software と Flathub）

## 安全のために

- **ストレージは暗号化されません。** 端末を手にした人は、中身を読み出せる可能性があります。大切な情報は入れないでください。
- SSH は鍵を登録したパソコンだけが使えます。パスワードでは入れません。
- パソコンに保存するバックアップは、決めたパスフレーズで暗号化されます。忘れると戻せません。
- ポートを開ける方法は [firewall.nft](system/overlay/usr/lib/omarchy-a/firewall.nft) の冒頭にあります。

## 対応機種

<!-- supported:start -->

**対象チップ:** Apple A5〜A13（インストール確認済み: A5、A6、A7、A8、A8X、A9、A9X、A10、A10X、A11、A12、MSM8974 Pro、MT8127）

**インストールして動いた機種:** iPad mini 1、iPhone 4s、iPhone 5、iPad Air、iPad mini 2、iPad mini 3、iPhone 5s、iPad mini 4、iPhone 6、iPhone 6 Plus、iPod touch 6、iPad Air 2、iPad 5、iPhone 6s、iPhone 6s Plus、iPhone SE、iPad Pro 12.9-inch、iPad Pro 9.7-inch、iPad 6、iPad 7、iPhone 7、iPhone 7 Plus、Apple TV 4K (1st generation)、iPad Pro (10.5-inch)、iPad Pro 2 (12.9-inch)、iPhone 8、iPhone 8 Plus、iPhone X、iPad 8、iPad mini 5、iPhone XR、iPhone XS、iPhone XS Max、Galaxy S5 (SM-G900F)、Fire TV Stick (2nd generation)

**GPU で滑らかに描画できる機種:** iPad mini 1、iPhone 4s、iPhone 5、iPad mini 4、iPhone 6、iPhone 6 Plus、iPod touch 6、iPad 5、iPhone 6s、iPhone 6s Plus、iPhone SE、iPad Pro 9.7-inch、iPad 6、iPad 7、iPhone 7、iPhone 7 Plus、iPad Pro (10.5-inch)、iPad Pro 2 (12.9-inch)、iPhone 8、iPhone 8 Plus、iPad 8、iPhone XR、iPhone XS Max、Galaxy S5 (SM-G900F)、Fire TV Stick (2nd generation)

<!-- supported:end -->

機種ごとの詳しい状況は、公式の[対応表（英語）](https://github.com/OrchardLinux/orchard/blob/main/docs/compatibility.md#does-my-device-work)で確認できます。

## 開発する人へ

| 知りたいこと | 場所 |
| --- | --- |
| ビルドの方法 | [BUILD.md](BUILD.md) |
| 起動とインストールの仕組み | [docs/how-it-works.md](docs/how-it-works.md) |
| 変更するときの決まり | [CONTRIBUTING.md](CONTRIBUTING.md) |
| 変更の履歴 | [CHANGELOG.md](CHANGELOG.md) |

iPad がなくても、エミュレーターで画面を確認できます。

```sh
sudo tools/emulate-desktop.sh
```

カーネルや機種への対応は、公式の [orchard](https://github.com/OrchardLinux/orchard) で開発されています。公式の開発を応援する場合は、[Henrik Klee さんへ寄付](https://buymeacoffee.com/henrikklee)できます。

ライセンスは [LICENSE](LICENSE) と [NOTICE](NOTICE) を参照してください。
