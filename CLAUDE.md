# CLAUDE.md

東方カラオケ検索管理サイト - DAM・JOYSOUNDの東方アレンジ楽曲を管理するRailsアプリケーション。

## クイックスタート

```bash
devbox shell          # 環境に入る
just up               # PostgreSQL + Rails サーバー起動
```

PATH に `just` がない（mise を有効化していない）シェルでは、`mise exec -- just up` または `make up` で実行する。

既存のデータを消すレシピ（`dbinit`、`db-restore`、`seed-originals` 系、`delete-expired-joysound` と、その `docker-*` 版）は実行前に確認を求める。非対話のシェルで確認に失敗したら、そこで止めてユーザーに報告する。ユーザーがこの会話でその操作をはっきり頼んだとき以外は、`--yes` を付けて確認を飛ばさない。

http://localhost:3000 でアクセス可能。3000（Rails）や 5432（PostgreSQL）が使用中なら空いているポートに自動で切り替わるため、実際のポートは `just status` で確認する。

## 技術スタック

- Ruby 4.0.10 / Rails 8.1 / PostgreSQL 19
- devbox (Nix ベース開発環境)
- just (コマンドランナー。`just` でレシピ一覧を表示)
- Algolia (検索)
- Ferrum (Webスクレイピング)

## 主要モデル

| モデル | 説明 |
|--------|------|
| Song | カラオケ楽曲（DAM, JOYSOUND, うたスキ） |
| DisplayArtist | アーティスト表示名 |
| Original | 東方原作 |
| OriginalSong | 原曲 |
| KaraokeDeliveryModel | カラオケ機種 |

## データ収集

- **DAM**: `DamArtistUrl`, `DamSong` モデル経由
- **JOYSOUND**: `JoysoundSong`, `JoysoundMusicPost` モデル経由
- 操作: `app/models/admin/operations/`

## 管理画面

独自の管理画面フレームワークをルートパス (`/`) にマウント。
- リソース定義: `app/models/admin/resources/`（`Admin::ResourceRegistry` に登録）
- コントローラー: `app/controllers/admin/`（一覧表示は `Admin::ResourcesController` + `Admin::ResourceIndexQuery`）
- 操作: `app/models/admin/operations/`
