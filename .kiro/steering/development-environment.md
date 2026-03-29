---
inclusion: auto
---

# 開発環境

## 技術スタック

- Ruby on Rails 8.x（myrss/ ディレクトリ）
- Supabase CLI ローカル（PostgreSQL 17, ポート 54322）
- Docker Compose（Rails アプリのみ）

## 起動方法

```bash
cd myrss
bin/dev
```

`bin/dev` は以下を順に実行する:
1. `npx supabase start` — Supabase スタック起動
2. `bin/setup_test_db` — テスト用 DB 作成（初回のみ実効）
3. `docker compose up web` — Rails アプリ起動

## 接続情報

| サービス | URL |
|---------|-----|
| Rails アプリ | http://localhost:3000 |
| Supabase Studio | http://localhost:54323 |
| PostgreSQL | postgres://postgres:postgres@127.0.0.1:54322/postgres |

## DB 操作

- マイグレーション作成: `npx supabase migration new <name>`
- マイグレーション適用: `npx supabase db reset`
- Rails スキーマ同期: `rails db:schema:dump`
- テスト実行: `bundle exec rspec`（myrss/ 内で実行）

## Docker 内の Rails から Supabase DB への接続

Rails コンテナは `host.docker.internal:54322` 経由で
ホスト側の Supabase PostgreSQL に接続する。
