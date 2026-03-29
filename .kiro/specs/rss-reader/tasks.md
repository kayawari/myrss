# 実装計画: RSSリーダー

## 概要

Ruby on Rails 8.x + Supabase CLI ローカル (PostgreSQL 17) + Hotwire (Turbo + Stimulus) を用いたRSSリーダーの実装計画。Supabase CLI + Docker Compose（Railsアプリのみ）で開発環境を構築し、Google OAuth 2.0認証、RSSサイト登録・管理、記事一覧表示（カーソルベース無限スクロール + リアルタイム更新）、カテゴリ管理を段階的に実装する。

## Tasks

- [ ] 1. プロジェクト初期セットアップとDocker環境構築
  - [x] 1.1 Rails 8.x プロジェクトの生成と Gemfile 設定
    - `rails new myrss --database=postgresql --css=plain --skip-jbuilder --skip-action-mailbox --skip-action-mailer --skip-action-text --skip-active-storage` でプロジェクト生成
    - Gemfile に `feedjira`, `faraday`, `omniauth`, `omniauth-google-oauth2`, `omniauth-rails_csrf_protection` を追加
    - Gemfile の development/test グループに `rspec-rails`, `factory_bot_rails`, `faker` を追加
    - Propshaft がアセットパイプラインとして設定されていることを確認
    - Solid Queue, Solid Cable, Solid Cache の設定を確認（Rails 8 標準）
    - _Requirements: 7.1, 7.2_

  - [x] 1.2 Docker Compose と Dockerfile の作成
    - Rails アプリケーション用の Dockerfile を作成
    - `docker-compose.yml` に Rails アプリと Supabase（PostgreSQL）サービスを定義
    - `docker compose up` で全サービスが起動しアプリにアクセス可能であることを確認
    - _Requirements: 7.1, 7.2, 7.3_

  - [x] 1.3 RSpec テストフレームワークのセットアップ
    - `rails generate rspec:install` を実行
    - `spec/rails_helper.rb` に FactoryBot の設定を追加
    - _Requirements: テスト戦略_

- [ ] 2. データベースマイグレーションと RLS 設定
  - [ ] 2.1 Supabase マイグレーションファイルの作成
    - `npx supabase migration new create_tables` で Supabase マイグレーションファイルを生成（`supabase/migrations/` 配下）
    - `users` テーブル: provider, uid, ユニーク制約 (provider, uid)
    - `rss_sites` テーブル: user_id, title, url, description, etag, last_modified, error_count, last_error_at, last_fetched_at, ユニーク制約 (user_id, url)
    - `categories` テーブル: user_id, name, ユニーク制約 (user_id, name)
    - `categorizations` テーブル: rss_site_id, category_id, ユニーク制約 (rss_site_id, category_id)
    - `articles` テーブル: rss_site_id (nullable), user_id, title, url, published_at, summary, rss_site_name, ユニーク制約 (user_id, url)
    - 設計書記載のインデックスを全て作成（カーソルベースページング用含む）
    - `npx supabase db reset` でマイグレーションを適用・検証
    - Rails 側の `db/schema.rb` は `npx supabase db reset` 後に `rails db:schema:dump` で生成
    - _Requirements: 2.1, 3.1, 4.1, 5.1, データモデル_

  - [ ] 2.2 Row Level Security (RLS) ポリシーの設定
    - `npx supabase migration new enable_rls` で RLS 用マイグレーションファイルを生成
    - 全テーブル（rss_sites, articles, categories, categorizations）に RLS を有効化
    - 各テーブルに `app.current_user_id` ベースの RLS ポリシーを作成
    - categorizations は rss_sites 経由のサブクエリで user_id を判定
    - `npx supabase db reset` で適用・検証
    - Supabase Studio（http://localhost:54323）で RLS ポリシーが正しく設定されていることを確認
    - _Requirements: 設計方針（IDOR防止 + RLS）_

- [ ] 3. モデル層の実装
  - [ ] 3.1 User モデルの実装
    - `provider`, `uid` のバリデーション（presence）
    - `has_many :rss_sites`, `has_many :articles`, `has_many :categories` のアソシエーション
    - `find_or_create_from_auth(auth)` クラスメソッド（OmniAuth auth hash からユーザーを検索または作成）
    - _Requirements: 1.3, 1.4_

  - [ ]* 3.2 Property 1 のプロパティテスト: Google認証によるユーザー作成の冪等性
    - **Property 1: Google認証によるユーザー作成の冪等性**
    - 同一の (provider, uid) で `find_or_create_from_auth` を複数回呼び出し、ユーザーレコード数が常に1であることを検証
    - **Validates: Requirements 1.3, 1.4**

  - [ ] 3.3 RssSite モデルの実装
    - `belongs_to :user`, `has_many :articles, dependent: :nullify` のアソシエーション
    - `has_many :categorizations, dependent: :destroy`, `has_many :categories, through: :categorizations`
    - `url` のバリデーション（presence, uniqueness scoped to user_id）
    - _Requirements: 2.1, 2.4, 2.7, 4.4_

  - [ ] 3.4 Article モデルの実装
    - `belongs_to :rss_site, optional: true`, `belongs_to :user` のアソシエーション
    - `title`, `url`, `published_at` のバリデーション（presence）
    - `url` のユニーク制約（scoped to user_id）
    - _Requirements: 3.1, 3.2_

  - [ ] 3.5 Category モデルと Categorization モデルの実装
    - Category: `belongs_to :user`, `has_many :categorizations, dependent: :destroy`, `has_many :rss_sites, through: :categorizations`
    - Category: `name` のバリデーション（presence, uniqueness scoped to user_id）
    - Categorization: `belongs_to :rss_site`, `belongs_to :category`
    - _Requirements: 5.1, 5.2, 5.3, 5.4_

  - [ ] 3.6 CursorPageable concern の実装
    - `app/models/concerns/cursor_pageable.rb` に `cursor_paginate(cursor:, limit: 20)` メソッドを実装
    - カーソルは `published_at` + `id` の複合キーで降順ソート
    - Article モデルと RssSite モデルに include
    - _Requirements: 3.6, 4.2_

  - [ ]* 3.7 Property 7 のプロパティテスト: カーソルベースページングの正確性
    - **Property 7: カーソルベースページングの正確性**
    - ランダムなレコードセットに対して全ページを順次取得し、(a) 各ページ内の降順維持、(b) ページ間の重複なし、(c) 全レコードの完全性を検証
    - **Validates: Requirements 3.1, 3.6, 4.2, 6.3**

- [ ] 4. チェックポイント - モデル層の検証
  - 全テストが通ることを確認し、ユーザーに質問があれば確認する。

- [ ] 5. セキュリティサービスの実装
  - [ ] 5.1 UrlValidator サービスの実装
    - `app/services/url_validator.rb` を作成
    - URL形式の検証（URI.parse）、スキーム検証（http/https のみ）
    - DNS解決してプライベートIPアドレス（127.0.0.0/8, 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16, 169.254.0.0/16, ::1, fc00::/7）を拒否
    - DNS Rebinding 対策: 解決済みIPアドレスを返却し、FeedParser がそのIPに直接接続
    - `InvalidSchemeError`, `PrivateAddressError` カスタム例外を定義
    - _Requirements: 2.5, 2.6_

  - [ ]* 5.2 Property 5 のプロパティテスト: プライベートIPアドレスへのリクエスト拒否
    - **Property 5: プライベートIPアドレスへのリクエスト拒否（SSRF防止）**
    - プライベートIPアドレスに解決されるURLに対して UrlValidator がエラーを返すことを検証
    - **Validates: Requirements 2.6**

  - [ ]* 5.3 Property 4 のプロパティテスト: 無効なURL入力の拒否
    - **Property 4: 無効なURL入力の拒否**
    - 無効な形式の文字列（空文字、スキームなし等）に対してバリデーションが失敗することを検証
    - **Validates: Requirements 2.4**

- [ ] 6. フィード解析・同期サービスの実装
  - [ ] 6.1 FeedParser サービスの実装
    - `app/services/feed_parser.rb` を作成
    - Faraday で HTTP GET（タイムアウト: 読み取り10秒、接続5秒）
    - `resolved_ip` 指定時はそのIPに直接接続（Host ヘッダーは元のホスト名）
    - 条件付きリクエスト（If-None-Match / If-Modified-Since）対応、304 時は nil を返す
    - Feedjira でXML解析、`strip_tags` でタイトル・概要をサニタイズ（XSS防止）
    - `Result`, `ArticleData` を Data.define で定義
    - `FetchError`, `ParseError` カスタム例外を定義
    - _Requirements: 6.1, 6.2, 6.3, 2.8_

  - [ ]* 6.2 Property 11 のプロパティテスト: フィードパースの正確性
    - **Property 11: フィードパースの正確性**
    - 有効な RSS 2.0 / Atom フィードXMLに対して、パース結果の各記事が必須フィールドを持つことを検証
    - **Validates: Requirements 6.1, 6.2**

  - [ ]* 6.3 Property 13 のプロパティテスト: 条件付きリクエストによる304処理
    - **Property 13: 条件付きリクエストによる304処理**
    - 304 Not Modified 時に記事追加なし・etag/last_modified 不変であることを検証
    - **Validates: 設計方針（外部サーバー負荷軽減）**

  - [ ] 6.4 FeedSyncService サービスの実装
    - `app/services/feed_sync_service.rb` を作成
    - `sync_all(user)`: RLS コンテキスト設定、error_count > MAX_ERROR_COUNT のサイトをスキップ
    - `sync(rss_site)`: UrlValidator → FeedParser → Article.upsert_all、成功時に error_count リセット、失敗時にインクリメント
    - 個別サイトの失敗は無視して他サイトの同期を継続
    - 新着記事がある場合、Turbo Streams でブロードキャスト
    - _Requirements: 3.1, 3.5_

  - [ ]* 6.5 Property 14 のプロパティテスト: バックオフ機構によるフェッチ自動停止
    - **Property 14: バックオフ機構によるフェッチ自動停止**
    - error_count が MAX_ERROR_COUNT を超えたサイトのフェッチがスキップされることを検証
    - **Validates: 設計方針（バックオフ機構）**

  - [ ] 6.6 FeedSyncJob の実装
    - `app/jobs/feed_sync_job.rb` を作成
    - `perform(user_id)`: User を検索し、FeedSyncService.sync_all を呼び出す
    - Solid Queue で非同期実行
    - _Requirements: 3.1_

- [ ] 7. チェックポイント - サービス層の検証
  - 全テストが通ることを確認し、ユーザーに質問があれば確認する。

- [ ] 8. 認証機能の実装（Google OAuth 2.0）
  - [ ] 8.1 OmniAuth の設定と SessionsController の実装
    - `config/initializers/omniauth.rb` に Google OAuth 2.0 の設定を追加
    - `app/controllers/sessions_controller.rb` を作成: new, create, destroy, failure アクション
    - `create` アクション: OmniAuth auth hash から `User.find_or_create_from_auth` を呼び出し、`reset_session` 後にセッション設定
    - ルーティング: `/login`, `/auth/google_oauth2/callback`, `/logout`, `/auth/failure`
    - _Requirements: 1.1, 1.2, 1.3, 1.4, 1.5, 1.6_

  - [ ] 8.2 ApplicationController の認証フィルターと RLS コンテキスト設定
    - `require_login` before_action で未ログインユーザーをリダイレクト
    - `current_user` ヘルパーメソッド
    - `set_rls_context` around_action で `SET LOCAL app.current_user_id` を実行
    - `protect_from_forgery with: :exception` を設定
    - _Requirements: 1.7, 設計方針（IDOR防止 + RLS）_

  - [ ]* 8.3 Property 2 のプロパティテスト: 未認証ユーザーのアクセス拒否
    - **Property 2: 未認証ユーザーのアクセス拒否**
    - 保護されたページのURLに未ログイン状態でアクセスした場合、ログインページにリダイレクトされることを検証
    - **Validates: Requirements 1.7**

  - [ ] 8.4 ログインページビューの作成
    - `app/views/sessions/new.html.erb` に Google ログインボタンを配置
    - _Requirements: 1.1_

- [ ] 9. RSSサイト管理機能の実装
  - [ ] 9.1 RssSitesController の実装
    - `app/controllers/rss_sites_controller.rb` を作成: index, new, create, destroy アクション
    - `create`: `params.expect(rss_site: [:url, category_ids: []])` でパラメータ取得
    - `create`: UrlValidator → FeedParser → RssSite.create（メタ情報のみ保存）
    - `destroy`: `current_user.rss_sites.find(params[:id])` で IDOR 防止、`dependent: :nullify` で記事保持
    - 全操作で `current_user` スコープを使用
    - _Requirements: 2.1, 2.2, 2.3, 2.4, 2.5, 2.6, 2.7, 2.8, 4.3, 4.4, 4.5_

  - [ ]* 9.2 Property 3 のプロパティテスト: 有効なRSSサイト登録によるDB保存
    - **Property 3: 有効なRSSサイト登録によるDB保存**
    - 有効なRSSフィードURLに対して RssSite の作成が成功し、DBにレコードが存在することを検証
    - **Validates: Requirements 2.1**

  - [ ]* 9.3 Property 6 のプロパティテスト: 重複URL登録の拒否
    - **Property 6: 重複URL登録の拒否**
    - 同一URLで2回作成を試み、2回目が失敗しレコード数が1のままであることを検証
    - **Validates: Requirements 2.7**

  - [ ]* 9.4 Property 9 のプロパティテスト: RSSサイト削除時の記事保持
    - **Property 9: RSSサイト削除時の記事保持**
    - RSSサイト削除後に関連記事が残存し、rss_site_id が null になることを検証
    - **Validates: Requirements 4.4**

  - [ ] 9.5 RSSサイト管理ビューの作成
    - `app/views/rss_sites/index.html.erb`: サイト一覧（タイトル、URL、カテゴリ、登録日時、削除ボタン、エラー状態表示）
    - `app/views/rss_sites/_rss_site.html.erb`: サイトパーシャル
    - `app/views/rss_sites/new.html.erb`: 登録フォーム（URL入力、カテゴリ選択）
    - 削除時の確認ダイアログ（Turbo の `data-turbo-confirm`）
    - _Requirements: 4.1, 4.3, 2.1, 2.3_

- [ ] 10. カテゴリ管理機能の実装
  - [ ] 10.1 CategoriesController の実装
    - `app/controllers/categories_controller.rb` を作成: index, create, destroy アクション
    - `create`: `params.expect(category: [:name])` でパラメータ取得
    - `destroy`: 中間テーブルのみ削除、RSSサイトは保持（`dependent: :destroy` on categorizations）
    - 全操作で `current_user` スコープを使用
    - _Requirements: 5.1, 5.2, 5.3, 5.4, 5.5_

  - [ ]* 10.2 Property 10 のプロパティテスト: カテゴリ削除時のRSSサイト保持
    - **Property 10: カテゴリ削除時のRSSサイト保持**
    - カテゴリ削除後にRSSサイトが残存し、中間テーブルのレコードのみ削除されることを検証
    - **Validates: Requirements 5.5**

  - [ ] 10.3 カテゴリ管理ビューの作成
    - `app/views/categories/index.html.erb`: カテゴリ一覧（名前、所属RSSサイト数、削除ボタン）+ 新規作成フォーム
    - _Requirements: 5.1, 5.2_

- [ ] 11. チェックポイント - コントローラー・ビューの検証
  - 全テストが通ることを確認し、ユーザーに質問があれば確認する。

- [ ] 12. 記事一覧・リアルタイム更新・無限スクロールの実装
  - [ ] 12.1 ArticlesController の実装
    - `app/controllers/articles_controller.rb` を作成: index アクション
    - 通常リクエスト: `current_user.articles.cursor_paginate(cursor:, limit: 20)` で記事取得 + `FeedSyncJob.perform_later(current_user.id)`
    - Turbo Frame リクエスト: 追加記事のパーシャルのみ返却（ジョブキックなし）
    - カテゴリフィルタリング: `category_id` パラメータで絞り込み
    - _Requirements: 3.1, 3.3, 3.6, 3.7_

  - [ ] 12.2 ActionCable の設定と ArticlesChannel の実装
    - `app/channels/application_cable/connection.rb`: セッション認証で未認証 WebSocket 接続を拒否
    - `app/channels/articles_channel.rb`: `articles:user_#{current_user.id}` ストリームを購読
    - Solid Cable アダプターの設定確認
    - _Requirements: 3.5_

  - [ ] 12.3 記事一覧ビューと Turbo Streams の実装
    - `app/views/articles/index.html.erb`: 記事一覧（Turbo Frame でラップ）、カテゴリフィルタ
    - `app/views/articles/_article.html.erb`: 記事パーシャル（タイトル、公開日時、配信元、概要、元URLリンク `target="_blank"`）
    - FeedSyncService からの Turbo Streams ブロードキャスト受信で新着記事をリアルタイム追加
    - _Requirements: 3.1, 3.2, 3.4, 3.5_

  - [ ] 12.4 InfiniteScrollController (Stimulus) の実装
    - `app/javascript/controllers/infinite_scroll_controller.js` を作成
    - IntersectionObserver で sentinel 要素を監視
    - 表示領域に入ったら次ページ URL に Turbo Frame リクエストを送信
    - `hasMore` が false の場合は監視を停止し、末尾メッセージを表示
    - _Requirements: 3.6, 3.7, 4.2_

- [ ] 13. IDOR防止の統合テスト
  - [ ]* 13.1 Property 8 のプロパティテスト: リソースの認可チェック
    - **Property 8: リソースの認可チェック（IDOR防止 + RLS）**
    - ユーザーAがユーザーBのリソースにアクセスを試みた場合、Rails スコープと RLS の両方で拒否されることを検証
    - **Validates: 設計方針（IDOR防止 + RLS）**

- [ ] 14. レイアウトとレスポンシブデザインの実装
  - [ ] 14.1 アプリケーションレイアウトとスタイルの実装
    - `app/views/layouts/application.html.erb`: ナビゲーション（記事一覧、RSSサイト管理、カテゴリ管理、ログアウト）
    - CSS: 色付けなし、レイアウトのみ、フォントサイズをブラウザ標準より1-2pt小さく
    - レスポンシブ: 768px未満で単一カラム、768px以上でデスクトップレイアウト
    - _Requirements: 8.1, 8.2, 8.3, 8.4, 8.5_

  - [ ] 14.2 ルーティングの設定
    - `config/routes.rb` に全ルートを定義
    - `root` を `articles#index` に設定
    - _Requirements: 3.1_

- [ ] 15. 最終チェックポイント - 全体統合の検証
  - 全テストが通ることを確認し、ユーザーに質問があれば確認する。

## Notes

- `*` マーク付きのタスクはオプションで、MVP を優先する場合はスキップ可能
- 各タスクは特定の要件を参照しており、トレーサビリティを確保
- チェックポイントで段階的に検証を実施
- プロパティテストは普遍的な正確性を検証し、ユニットテストは具体的なエッジケースを検証
