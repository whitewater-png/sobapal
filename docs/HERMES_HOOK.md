# Hermes の作業も Deskpet に見守ってもらう（案 11）

Hermes の「シェルフック」から Deskpet の `--hermes-hook` を呼ぶと、Claude Code と同じように次の動きをします。

| Hermes の場面 | Deskpet の動き |
|---|---|
| `post_tool_call`（道具を 1 つ使い終えた） | 「作業中」の絵になる（メニューにも「作業中 1」） |
| `on_session_end`（返事が終わった） | 道具を使った返事で、**最初の道具が終わってから 30 秒以上** たっていたら「終わりました」と知らせて跳ねる。短い返事のときは黙って「作業中」を解く（道具を使わない返事や、長い道具を 1 回だけ使った返事は、何分かかっても「作業中」の覚えが無いので知らせません） |
| 失敗・中断で終わった `on_session_end` | 「失敗」とは言わず、黙って「作業中」を解く |
| それ以外の場面・読めない JSON | 何もしない |

Deskpet は Hermes の設定には **何も書きません**。下の手順は、あなたが自分で `config.yaml` に足すものです。
`--hermes-hook` は何も出力せず、必ず終了コード 0 で、1 秒以内に終わります（Hermes を止めません）。

## 設定の例

入れたいプロファイルの `config.yaml`（既定なら `~/.hermes/config.yaml`、プロファイルなら `~/.hermes/profiles/<名前>/config.yaml`）に足します。

```yaml
hooks:
  post_tool_call:
    - command: "~/Applications/deskpet.app/Contents/MacOS/deskpet --hermes-hook"
      timeout: 3
  on_session_end:
    - command: "~/Applications/deskpet.app/Contents/MacOS/deskpet --hermes-hook"
      timeout: 3
```

- `command` の先頭の `~` は Hermes が展開します（Hermes のソースの `os.path.expanduser(spec.command)` で確認）。Deskpet を別の場所に置いているときは、その場所に変えてください。
- `timeout` は秒です。Deskpet は 1 秒以内に終わるので 3 で十分です（Hermes の既定は 60、上限 300）。
- `matcher`（道具の名前の絞り込み）は付けません。付けると、その道具のときだけ「作業中」になります。
- `hooks:` がすでにあるときは、その中に `post_tool_call:` と `on_session_end:` の項目を足します（`hooks:` を 2 つ書かない）。

## `pre_tool_call` は使いません

`pre_tool_call`（道具を使う **前**）は、Hermes の動きを止めたり、道具の呼び出しを断ったり、引数を書き換えたりできる場面です。
`fail_closed: true` を付けると、フックが失敗・時間切れのたびに道具が止まります。
Deskpet は「作業中かどうか」を知りたいだけなので、止める力のない `post_tool_call` と `on_session_end` だけを使います。
万一 Deskpet が起動できなくても、この 2 つなら Hermes は止まりません（失敗しても警告が出るだけで先へ進みます）。

## 初回に Hermes が確認を出します

Hermes は、シェルフックを初めて見たとき、`(場面, command)` の組ごとに **「このフックを許可しますか」と確認** します。
許可した結果は `~/.hermes/shell-hooks-allowlist.json`（プロファイルなら `~/.hermes/profiles/<名前>/shell-hooks-allowlist.json`）に残ります。

- 確認が出るのは、ターミナルで開いた `hermes chat` のときだけです。ゲートウェイ・cron・`hermes acp` などでは確認が出ず、許可していないフックは **黙って登録されません**（ログに警告）。先に `hermes chat` で一度許可してください。
- `command` の文字列を変えると、もう一度確認されます。
- `--accept-hooks`・環境変数 `HERMES_ACCEPT_HOOKS=1`・`hooks_auto_accept: true` でも通りますが、Deskpet の側からはおすすめしません（ほかのフックも自動で許可されるため）。
- 状況は `hermes hooks list` / `hermes hooks doctor` で見られます。やめるときは `config.yaml` から項目を消し、許可も消します（`revoke` には command の文字列そのものが要ります）。
  ```sh
  hermes hooks revoke "~/Applications/deskpet.app/Contents/MacOS/deskpet --hermes-hook"
  ```

## どのプロファイルに入れるか

あなたが決めてください。フックは **入れたプロファイルの作業だけ** を見守ります（プロファイルごとに `config.yaml` が別です）。
複数のプロファイルに入れてもかまいません。Deskpet 側では `hermes:<プロファイル名>:<セッション ID>` という名前で別々に数えるので、混ざりません。
`default` 以外のプロファイルの完了は「Hermes（henrietta）の作業が終わりました。」のようにプロファイル名が付きます。

## 一部の画面でフックが動かない報告があります（要確認）

Hermes の文書では、シェルフックは CLI・ゲートウェイ・Desktop・TUI・ダッシュボードのチャットで動くと書かれています。
一方で「一部の画面で動かない」という報告があり、Hermes のバージョンにもよるようです。**自分の使い方で、実際に Deskpet が反応するかを一度確かめてください。**

確かめ方：

1. Deskpet を起動して、設定の「Claude Code・見張りの知らせ」がオンであることを確かめる（オフだと Hermes の合図も受け取りません）。
2. 手で送ってみる（動いている Deskpet に届きます）。
   ```sh
   echo '{"hook_event_name":"post_tool_call","session_id":"test","profile":"default"}' \
     | ~/Applications/deskpet.app/Contents/MacOS/deskpet --hermes-hook
   ```
   キャラが「作業中」の絵になり、右クリックのメニューに「知らせ：作業中 1」が出れば、Deskpet 側は大丈夫です（30 分たつか、`on_session_end` を送ると消えます）。
3. Hermes を使う画面で、30 秒以上かかる作業をひとつ頼み、終わったときに Deskpet が知らせるかを見る。

## 中で何をしているか

- 「最初の作業中の時刻」は、受け取る側（Deskpet 本体）からは見えないので、送る側が `~/Library/Application Support/deskpet/hermes-sessions.json` に覚えます（セッション名ごとの最初と最後の作業中の時刻だけ。1 日たつと消えます）。`on_session_end` のたびに、そのセッションの覚えは消します。
- 作業中の合図が 30 分以上とだえたら、別の作業として数え直します（途中で止まった作業の覚えが、次の返事を「長い作業」と誤認しないため）。
- 同時に何本も呼ばれても壊れないよう、ファイルをロックして書きます。取れなかったときは覚えなしで続け、「作業中」は送り、終わりは黙って解除にします。
- 標準入力が 0.6 秒以内に読めなければ（Hermes が止まっているなど）何もせずに終わります。どんな場合も 0.9 秒で必ず終了コード 0 で終わります。
- 道具を 1 つ使うたびに Deskpet の実行ファイルが 1 回起動します（合図を送るぶんで 0.2 秒ほど。実測）。道具を何十回も使う作業では、そのぶん Hermes の待ち時間が増えます。気になるときは `post_tool_call` の項目を外してください（「作業中」の絵は出なくなり、30 秒以上の判定もできなくなるため、完了の知らせも出ません）。

## まだ実機で確かめていないこと

- 子エージェント（`delegate_task` など）は別の `session_id` で動くので、30 秒以上動いた子の終わりでも「終わりました」が出ることがあります。
- Hermes が会話を圧縮して `session_id` が替わると、古い ID の「作業中」が最大 30 分残ることがあります（30 分で自動的に消えます）。
- どちらも本物の Hermes では確かめていません。気になったときは、出た場面を教えてください（子の終わりを数えない、などの直し方を検討します）。
