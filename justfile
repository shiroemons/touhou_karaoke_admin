# Docker 以外のプロジェクトコマンドの正本。一覧は引数なしの just（= just help）で表示する。
# Makefile は make <recipe> を just へ委譲する互換入口として残し、Docker 用のコマンドは Makefile にだけ置く。
# レシピやエイリアスを足したら Makefile の TASKS にも足す（test/integration/justfile_consistency_test.rb で検査する）。
# just はレシピ名に ":" を使えないため、旧 Task の db:backup / db:restore は db-backup / db-restore にした。
# [script] のレシピは bash -eo pipefail で動く。未定義の変数も止めたいレシピは本文で set -u する。
# 既存のデータを消すレシピには [confirm] を付ける。確認を省くときは just --yes <recipe> とする
# （AI エージェントは、ユーザーがその操作を明示的に頼んだとき以外は --yes を付けない。AGENTS.md 参照）。
# rollback / migrate-redo は開発で頻繁に使うため、あえて確認を付けていない。
# 「このリポジトリのサービスか」の判定は script/devbox-ports（owns / own-pids）に集める。

set lazy
set quiet
set shell := ["bash", "-eo", "pipefail", "-c"]
set script-interpreter := ["bash", "-eo", "pipefail"]

devbox_ports := "sh script/devbox-ports"

# 起動中の PostgreSQL のポートを devbox の中のコマンドに渡す。devbox.json の init_hook も同じ値を設定するが、
# devbox shell の中から呼ぶと init_hook は動かないため、レシピでは devbox run を直接書かずにこの変数を使う。
pg_port := `sh script/devbox-ports pg-port`
devbox_run := "devbox run --env PGPORT=" + pg_port

pg_pid_file := ".devbox/virtenv/postgresql_19/data/postmaster.pid"
just := quote(just_executable()) + " --justfile " + quote(justfile())

# db-restore の確認文に出す、リストアに使うバックアップ（devbox.json の db:restore と同じ選び方）
latest_backup := `find tmp/data -maxdepth 1 -type f -name 'touhou_karaoke_admin-????????-??????.bak' -print 2>/dev/null | sort | tail -n 1 || true`
restore_target := env('BACKUP_FILE', if latest_backup == "" { "（バックアップが見つかりません）" } else { latest_backup })

alias ps := status
alias doctor := health
alias restart := recover
alias test := minitest
alias db-dump := db-backup

# 利用可能なレシピを表示
[default]
help:
    {{ just }} --list --unsorted
    echo ""
    echo "Docker 環境のコマンドは make help で表示します。"

# devbox環境を初期化
[group('セットアップ')]
setup:
    {{ devbox_run }} setup

# Git hooksを設定
[group('セットアップ')]
setup-git-hooks:
    git config --local core.hooksPath .githooks

# devbox shellに入る
[group('セットアップ')]
[no-exit-message]
shell:
    devbox shell

# 開発環境のツールバージョンを表示
[group('セットアップ')]
[script]
versions:
    # 表示するだけなので、途中のコマンドが失敗しても up / recover を止めない（旧 Task と同じ）
    set +o pipefail
    {{ devbox_run }} -- bash -c 'echo "Ruby: $(ruby --version)"; echo "Rails: $(bin/rails --version 2>/dev/null || echo N/A)"; echo "Node: $(node --version)"; echo "Yarn: $(yarn --version)"; echo "PostgreSQL: $(psql --version)"; echo "Bundler: $(bundler --version 2>/dev/null)"' 2>&1 \
      | grep -v '東方カラオケ' \
      | grep -v 'warning:' \
      | grep -v '/nix/store' \
      | grep -v '^Info:' \
      | grep -v '^$' \
      | sed -e 's/ruby //' -e 's/Rails //' -e 's/psql (PostgreSQL) //' -e 's/Bundler version //' -e 's/ (.*//'

# PostgreSQLとRailsサーバーをバックグラウンド起動（ポート競合時は自動切替）
[group('サービス管理')]
[script]
up: && versions status
    set -u
    ports="$({{ devbox_ports }} select)"
    eval "$ports"
    if [ "$DEVBOX_PORTS_EXISTING" = "1" ]; then
      echo "サービスは既に起動しています (http://localhost:${RAILS_PORT}/admin)"
    else
      pid_file="{{ pg_pid_file }}"
      if [ -f "$pid_file" ]; then
        pid=$(head -1 "$pid_file")
        if ! kill -0 "$pid" 2>/dev/null; then
          echo "古いpostmaster.pidを検出しました。削除します..."
          rm -f "$pid_file"
        fi
      fi
      if ! devbox services up \
        --env "PORT=$RAILS_PORT" \
        --env "PGPORT=$PG_PORT" \
        --env "DEVBOX_PC_PORT_NUM=$DEVBOX_PC_PORT_NUM" \
        -b --pcport "$DEVBOX_PC_PORT_NUM"; then
        {{ devbox_ports }} clear
        exit 1
      fi
      echo "サービスを起動しました (http://localhost:${RAILS_PORT}/admin)"
    fi

# PostgreSQLとRailsサーバーをTUIモードで起動
[group('サービス管理')]
[no-exit-message]
[script]
tui:
    set -u
    ports="$({{ devbox_ports }} select)"
    eval "$ports"
    if [ "$DEVBOX_PORTS_EXISTING" = "1" ]; then
      echo "サービスは既にバックグラウンドで起動しています。just down で止めてから実行してください。" >&2
      exit 1
    fi
    devbox services up \
      --env "PORT=$RAILS_PORT" \
      --env "PGPORT=$PG_PORT" \
      --env "DEVBOX_PC_PORT_NUM=$DEVBOX_PC_PORT_NUM" \
      --pcport "$DEVBOX_PC_PORT_NUM"

# devboxサービスを停止
[group('サービス管理')]
[script]
down:
    set -u
    ports="$({{ devbox_ports }} read)"
    eval "$ports"
    if {{ devbox_ports }} owns "$DEVBOX_PC_PORT_NUM"; then
      curl -fsS --max-time 30 -X POST "http://localhost:${DEVBOX_PC_PORT_NUM}/project/stop" >/dev/null 2>&1 \
        || devbox services stop --env "DEVBOX_PC_PORT_NUM=$DEVBOX_PC_PORT_NUM" 2>/dev/null || true
      {{ devbox_ports }} clear
      echo "サービスを停止しました"
    else
      echo "サービスは起動していません"
      if [ -n "$({{ devbox_ports }} own-pids 2>/dev/null)" ]; then
        echo "このリポジトリのプロセスがポートに残っています。just recover-force で止めてから起動し直せます。"
      fi
    fi

# devboxサービスの状態を表示
[group('サービス管理')]
[script]
status:
    ports="$({{ devbox_ports }} read)"
    eval "$ports"
    services_running=0
    if {{ devbox_ports }} owns "$DEVBOX_PC_PORT_NUM"; then
      services_running=1
      echo "Services:   Running (Process Compose port ${DEVBOX_PC_PORT_NUM})"
    else
      echo "Services:   Not running"
    fi
    if curl -fsS "http://127.0.0.1:${RAILS_PORT}/up" >/dev/null 2>&1; then
      if {{ devbox_ports }} owns "$RAILS_PORT"; then
        echo "Rails:      Ready (http://localhost:${RAILS_PORT}/up)"
      else
        echo "Rails:      Not running (port ${RAILS_PORT} は別のプロジェクトのプロセスが使用中)"
      fi
    elif [ "$services_running" = 1 ]; then
      echo "Rails:      Not ready (起動中なら数秒待ってください。just health で詳しく確認できます)"
    else
      echo "Rails:      Not running (expected http://localhost:${RAILS_PORT}/up)"
    fi
    if {{ devbox_run }} -- pg_isready -h /tmp -p "$PG_PORT" >/dev/null 2>&1; then
      if {{ devbox_ports }} owns "$PG_PORT"; then
        echo "PostgreSQL: Ready (/tmp:${PG_PORT})"
      else
        echo "PostgreSQL: Not running (port ${PG_PORT} は別のプロジェクトのプロセスが使用中)"
      fi
    else
      echo "PostgreSQL: Not running"
    fi

# devboxサービスを停止して再起動
[group('サービス管理')]
recover: down up _wait-for-rails

# 通常停止し、残った孤児プロセスも止めて再起動（他プロジェクトは止めない）
[group('サービス管理')]
recover-force: down kill-orphan-ports up _wait-for-rails

# 古いPIDを削除してPostgreSQLを再起動
[group('サービス管理')]
fix-pg: && down _remove-pg-pid up
    echo "PostgreSQLを修復します..."

# RailsとPostgreSQLの状態を確認
[group('サービス管理')]
[script]
health:
    echo "=== devbox services ==="
    {{ just }} status
    ports="$({{ devbox_ports }} read)"
    eval "$ports"
    echo ""
    echo "=== listening ports ==="
    lsof -iTCP -sTCP:LISTEN -P 2>/dev/null | grep -E ":(${RAILS_PORT}|${DEVBOX_PC_PORT_NUM}|${PG_PORT})" || true
    if ! curl -fsS "http://127.0.0.1:${RAILS_PORT}/up" >/dev/null 2>&1; then
      if (lsof -tiTCP:"$RAILS_PORT" -sTCP:LISTEN >/dev/null 2>&1 || lsof -tiTCP:"$PG_PORT" -sTCP:LISTEN >/dev/null 2>&1); then
        echo ""
        echo "WARNING: 想定ポートが使用中ですが、サービスがReadyではありません。just recover で再起動できます。"
      fi
    fi
    echo ""
    echo "=== HTTP health ==="
    curl -s -o /dev/null -w '  /up    status=%{http_code} time=%{time_total}s\n' "http://127.0.0.1:${RAILS_PORT}/up" || true
    curl -s -o /dev/null -w '  /admin status=%{http_code} time=%{time_total}s\n' "http://127.0.0.1:${RAILS_PORT}/admin" || true

# ポートに残ったこのリポジトリの孤児プロセスを停止（他プロジェクトは止めない）
[group('サービス管理')]
[script]
kill-orphan-ports:
    # 3000・Railsのポート・5432・PostgreSQLのポート・Process Composeのポートで待ち受けるプロセスのうち、
    # このリポジトリのものだけが対象。同じポートを使う兄弟リポジトリなどのプロセスは対象外と表示する。
    pids="$({{ devbox_ports }} own-pids)"
    if [ -z "$pids" ]; then
      echo "止める孤児プロセスはありません"
      exit 0
    fi
    echo "孤児プロセスを停止します: $(echo $pids)"
    kill $pids 2>/dev/null || true
    sleep 2
    pids="$({{ devbox_ports }} own-pids 2>/dev/null)"
    if [ -n "$pids" ]; then
      echo "通常終了しない孤児プロセスを強制停止します: $(echo $pids)"
      kill -9 $pids 2>/dev/null || true
      sleep 1
    fi

# Railsのdevelopment.logを表示
[group('サービス管理')]
[no-exit-message]
logs:
    tail -f log/development.log

# Railsサーバーを起動（ポート競合時は自動切替）
[group('サービス管理')]
[no-exit-message]
[script]
server:
    set -u
    ports="$({{ devbox_ports }} new)"
    eval "$ports"
    echo "Railsを http://localhost:${RAILS_PORT} で起動します"
    exec {{ devbox_run }} --env "PORT=$RAILS_PORT" server

# Solid Queue workerを起動
[group('サービス管理')]
[no-exit-message]
jobs:
    {{ devbox_run }} jobs

# Railsコンソールを起動
[group('Rails')]
[no-exit-message]
console:
    {{ devbox_run }} console

# サンドボックスモードのRailsコンソールを起動
[group('Rails')]
[no-exit-message]
console-sandbox:
    {{ devbox_run }} console:sandbox

# bundle installを実行
[group('Rails')]
bundle:
    {{ devbox_run }} bundle

# DBをdropしてsetup（既存のデータは消える）
[confirm("開発DBを drop して作り直します。既存のデータは消えます。続けますか？ [y/N]")]
[group('DB')]
dbinit:
    {{ devbox_run }} db:init

# DBコンソールを起動
[group('DB')]
[no-exit-message]
dbconsole:
    {{ devbox_run }} db:console

# マイグレーションを実行
[group('DB')]
migrate:
    {{ devbox_run }} db:migrate

# 最後のマイグレーションをやり直し
[group('DB')]
migrate-redo:
    {{ devbox_run }} db:migrate:redo

# マイグレーションをロールバック
[group('DB')]
rollback:
    {{ devbox_run }} db:rollback

# db:seedを実行
[group('DB')]
dbseed:
    {{ devbox_run }} db:seed

# 開発DBを圧縮形式で日付付きバックアップ
[group('DB')]
db-backup:
    {{ devbox_run }} db:backup

# 開発DBをバックアップで上書きリストア（BACKUP_FILEで対象を指定できる。今のデータは消える）
[confirm("開発DBを " + restore_target + " の内容で上書きします。今のデータは消えます。続けますか？ [y/N]")]
[group('DB')]
db-restore:
    {{ devbox_run }} db:restore

# 原作・原曲データをupsert
[group('原作・原曲データ')]
update-originals-all:
    {{ devbox_run }} update:originals

# 原作データをtruncateして再投入
[confirm("原作データを truncate して入れ直します。続けますか？ [y/N]")]
[group('原作・原曲データ')]
seed-originals:
    {{ devbox_run }} seed:originals

# 原曲データをtruncateして再投入
[confirm("原曲データを truncate して入れ直します。続けますか？ [y/N]")]
[group('原作・原曲データ')]
seed-original-songs:
    {{ devbox_run }} seed:original_songs

# 原作・原曲データをtruncateして再投入
[confirm("原作・原曲データを truncate して入れ直します。続けますか？ [y/N]")]
[group('原作・原曲データ')]
seed-originals-all:
    {{ devbox_run }} seed:originals:all

# Minitestを実行
[group('テスト・Lint')]
minitest:
    {{ devbox_run }} test

# JavaScriptテストを実行
[group('テスト・Lint')]
js-test:
    {{ devbox_run }} -- yarn test:js

# Minitest後にCSS/JSアセットをビルド
[group('テスト・Lint')]
minitest-assets: minitest
    {{ devbox_run }} test:assets

# RuboCopを実行
[group('テスト・Lint')]
rubocop:
    {{ devbox_run }} rubocop

# RuboCopの安全な自動修正
[group('テスト・Lint')]
rubocop-correct:
    {{ devbox_run }} rubocop:fix

# RuboCopの全自動修正
[group('テスト・Lint')]
rubocop-correct-all:
    {{ devbox_run }} rubocop:fix:all

# JavaScriptアセットをビルド
[group('アセット')]
build:
    {{ devbox_run }} -- yarn build

# Tailwind CSSをビルド
[group('アセット')]
build-css:
    {{ devbox_run }} -- yarn build:css

# Playwright CLIを起動
[group('アセット')]
[no-exit-message]
playwright-cli:
    {{ devbox_run }} -- yarn playwright-cli

# Algolia向けJSONを出力
[group('データ入出力・保守')]
export-for-algolia:
    {{ devbox_run }} export:algolia

# Algoliaとの差分を確認
[group('データ入出力・保守')]
check-algolia:
    {{ devbox_run }} check:algolia

# カラオケ楽曲をエクスポート
[group('データ入出力・保守')]
export-karaoke-songs:
    {{ devbox_run }} export:karaoke

# カラオケ楽曲をインポート
[group('データ入出力・保守')]
import-karaoke-songs:
    {{ devbox_run }} import:karaoke

# 表示用アーティストをエクスポート
[group('データ入出力・保守')]
export-display-artists:
    {{ devbox_run }} export:artists

# 表示用アーティストをインポート
[group('データ入出力・保守')]
import-display-artists:
    {{ devbox_run }} import:artists

# 東方楽曲データをインポート
[group('データ入出力・保守')]
import-touhou-music:
    {{ devbox_run }} import:touhou

# 東方楽曲データを軽量インポート
[group('データ入出力・保守')]
import-touhou-music-slim:
    {{ devbox_run }} import:touhou:slim

# 統計情報を生成
[group('データ入出力・保守')]
stats:
    {{ devbox_run }} stats

# unique indexを妨げる重複を報告
[group('データ入出力・保守')]
data-duplicate-report:
    {{ devbox_run }} data:duplicates

# データを変更せず重複行の影響を報告
[group('データ入出力・保守')]
data-duplicate-impact-report:
    {{ devbox_run }} -- bin/rails data_integrity:duplicate_impact_report

# 配信期限切れのJOYSOUNDレコードを確認
[group('JOYSOUND ミュージックポスト保守')]
check-expired-joysound:
    {{ devbox_run }} check:joysound

# 配信期限切れのJOYSOUNDレコードをAlgoliaから削除
[confirm("配信期限切れの JOYSOUND レコードを Algolia から削除します。続けますか？ [y/N]")]
[group('JOYSOUND ミュージックポスト保守')]
delete-expired-joysound:
    {{ devbox_run }} delete:joysound

# Railsの /up を待ち、最後に health を表示する（recover / recover-force から使う）
[private]
[script]
_wait-for-rails:
    set -u
    ports="$({{ devbox_ports }} read)"
    eval "$ports"
    echo "Railsの /up を待機します"
    for _ in $(seq 1 30); do
      if curl -fsS "http://127.0.0.1:${RAILS_PORT}/up" >/dev/null 2>&1; then
        echo "Rails is ready (http://localhost:${RAILS_PORT})"
        {{ just }} health
        exit 0
      fi
      sleep 1
    done
    echo "Rails did not become ready within 30 seconds"
    {{ just }} health
    exit 1

# fix-pg から使う。停止したあとに古い postmaster.pid を消す。
# PostgreSQL がまだ動いていれば消さずに止める（PID が別のプロセスに再利用された古いファイルは消す）。
[private]
[script]
_remove-pg-pid:
    pid_file={{ quote(pg_pid_file) }}
    if [ ! -f "$pid_file" ]; then
      echo "postmaster.pidはありません。再起動します..."
      exit 0
    fi
    pid="$(head -1 "$pid_file")"
    case "$(ps -p "$pid" -o comm= 2>/dev/null || true)" in
      *postgres*)
        echo "PostgreSQL (PID=$pid) がまだ動いているため、postmaster.pidは消しません。just recover-force で止めてください。" >&2
        exit 1
        ;;
    esac
    rm -f "$pid_file"
    echo "postmaster.pidを削除しました。再起動します..."
