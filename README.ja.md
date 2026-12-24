# 合蓋不睡（HeatGuard）

[繁體中文](README.md) | [English](README.en.md) | 日本語 | [한국어](README.ko.md)

macOS のメニューバー アプリです。オンにすると、蓋を閉じても Mac が作業を続けます。過熱、CPU 高負荷、電池残量低下のときはスリープを元に戻します。

> **パスワード不要の権限がないと、安全のための自動オフはスリープを自動で戻せません。** 先に権限をインストールし、動作中の Mac をカバンに入れないでください。

## インストール

- macOS 13 以降（Apple Silicon と Intel）。
- [GitHub Releases](https://github.com/IaMuSC/HeatGuard/releases) からダウンロードします。
- Apple の公証は受けていないため、初回はブロックされます。「システム設定」→「プライバシーとセキュリティ」で「このまま開く」を押します。

## 使い方

メニューバーの「フタ閉じスリープ防止をオン」で開始し、もう一度選ぶと終了します。しきい値、自動化、通知、言語は「設定…」で変更します。

## 安全上の自動オフ

| 項目 | 既定値 |
| --- | --- |
| CPU | 75% で警告、85% でオフ |
| 温度 | 65°C で警告、80°C でオフ（Intel では取得不可） |
| システムの熱状態 | serious / critical で即オフ |
| バッテリー | 電池使用中で 20% 以下ならオフ |
| 電源を抜いたとき、タイマー | 既定では無効 |

自動オフ後に自動で再開はしません。ハードウェアの安全を保証するものではありません。

## 自動オン・オフ

「設定… → 自動オン」で監視するツールを選びます。実行中は自動でオンになります。終了時やタイマー切れのときは 10 秒確認し、返事がなければオフにします。パスワード不要の権限が必要です。

## パスワード不要の権限

設定で「インストール…」を押し、管理者パスワードを一度入力します。ルールは `/etc/sudoers.d/heat-guard-off` に保存され、次の 2 つのコマンドだけを許可します。

```
<user> ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 1, /usr/bin/pmset -a disablesleep 0
```

削除は設定の「削除…」から行います。

## 更新

「設定」の一般タブで確認します。新しい版があれば「今すぐダウンロードして更新」を選びます。先にオフにしてください。1.1.3 からは一度だけ手動でダウンロードします。

## プライバシーと寄付

個人情報は収集しません。通信は GitHub の更新確認だけで、オフにできます。寄付メニューは [芒草心慈善協会](https://www.homelesstaiwan.org/) へのリンクで、HeatGuard はお金を扱いません。

## アンインストール

1. オフにして、ログイン時の起動を解除します。
2. 設定でパスワード不要の権限を削除します。
3. `HeatGuard.app` をゴミ箱に入れます。

クラッシュ復旧ツールを入れた場合は、代わりにソースのフォルダで `sudo bash scripts/uninstall.sh` を実行します。

## 開発

```sh
./Tests/run-tests.sh
./build.sh
./release.sh
```

クラッシュ復旧（任意）：`bash scripts/install-watchdog.sh`。AI エージェント向けの説明は `skills/heatguard-agent/SKILL.md`。

[MIT License](LICENSE)。温度の取得には [macmon](https://github.com/vladkens/macmon) を使います。`THIRD_PARTY_NOTICES.md` を参照してください。
