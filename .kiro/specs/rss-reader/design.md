# 技術設計書: RSSリーダー

## 概要

Ruby on Rails と Supabase (PostgreSQL) を用いた自作RSSリーダーのWebアプリケーション。ユーザーはRSSサイトを登録し、フィードから取得した記事を一覧表示・管理できる。開発環境は Supabase CLI + Docker Compose で構成する。Supabase CLI（`npx supabase start`）でPostgreSQLを含むSupabaseスタックをローカル起動し、Docker ComposeではRailsアプリのみを管理する。

### 主要な技術スタック

- **バックエンド**: Ruby on Rails 8.x
- **データベース**: Supabase CLI ローカル (PostgreSQL 17)
- **認証**: OmniAuth + omniauth-google-oauth2 gem（Google OAuth 2.0）
- **フィード解析**: Feedjira gem
- **HTTP通信**: Faraday gem
- **フロントエンド**: Rails標準のERB + Turbo (Hotwire) + Stimulus
- **無限スクロール**: Stimulus controller + Turbo Frames
- **リアルタイム更新**: Turbo Streams + ActionCable（Solid Cable アダプター）
- **バックグラウンドジョブ**: Active Job + Solid Queue（Rails 8標準）
- **アセットパイプライン**: Propshaft（Rails 8標準）
- **開発環境**: Supabase CLI（`npx supabase start`）+ Docker Compose（Railsアプリのみ）

### 設計方針

- Rails標準のMVCアーキテクチャに従う
- Rails 8の Solid Trifecta（Solid Queue, Solid Cable, Solid Cache）を活用し、Redis等の外部依存を排除する
- パラメータ処理には Rails 8 の `params.expect` を使用する（`params.require().permit()` の代替）
- アセットパイプラインは Propshaft（Rails 8標準）を使用する
- SPAフレームワークは使用せず、Hotwire (Turbo + Stimulus) でインタラクティブなUIを実現
- カーソルベースページングにより、大量データでも安定したパフォーマンスを確保
- RSSサイト削除時に関連記事は削除しない（`dependent: :nullify`）
- 記事一覧ページアクセス時はDBの既存データを即座に返し、バックグラウンドジョブでフィード同期を行う
- 新着記事はTurbo Streams（ActionCable）でリアルタイムにUIへ反映する
- Google OAuth 2.0による認証を実装し、全ページでログインを必須とする
- RSSサイトと記事はユーザーごとに分離する
- 全リソース操作で `current_user` スコープによる認可チェックを行い、IDOR（Insecure Direct Object Reference）を防止する
- Supabase RLS（Row Level Security）を全テーブルで有効にし、DBレベルでユーザーごとのデータ分離を強制する。Rails側では各リクエストで `SET LOCAL role` と `SET LOCAL request.jwt.claims` を実行してRLSコンテキストを設定する
- RSSフィードから取得したコンテンツ（title, summary）はHTMLタグを除去してサニタイズし、XSSを防止する
- ActionCable接続レベルでセッション認証を行い、未認証のWebSocket接続を拒否する
- Rails標準のCSRF保護（`protect_from_forgery`）を有効にし、セッション固定攻撃対策としてログイン成功時に `reset_session` を実行する
- UrlValidatorでDNS解決したIPアドレスを直接Faradayに渡し、DNS Rebinding攻撃を防止する
- 条件付きリクエスト（ETag / If-Modified-Since）で外部サーバーへの負荷を軽減する
- 連続エラーが閾値を超えたサイトはフェッチを自動停止するバックオフ機構を備える

## アーキテクチャ

### システム構成図

```mermaid
graph TB
    subgraph "Supabase CLI (npx supabase start)"
        Supabase[Supabase<br/>PostgreSQL :54322]
        Studio[Supabase Studio<br/>:54323]
    end

    subgraph "Docker Compose"
        Rails[Rails App<br/>Port 3000]
    end

    User[ブラウザ] -->|HTTP| Rails
    User -->|HTTP| Studio
    Rails -->|SQL via host.docker.internal| Supabase
    Rails -->|HTTP GET| ExternalRSS[外部RSSフィード]
```

### リクエストフロー

```mermaid
sequenceDiagram
    participant U as ブラウザ
    participant R as Rails Controller
    participant S as Service Layer
    participant Q as Background Job
    participant DB as PostgreSQL
    participant Ext as 外部RSSフィード
    participant WS as ActionCable

    Note over U,DB: RSSサイト登録フロー
    U->>R: POST /rss_sites (URL)
    R->>S: FeedParser.call(url)
    S->>Ext: HTTP GET (RSS XML)
    Ext-->>S: XML Response
    S-->>R: パース結果 (サイト情報のみ)
    R->>DB: RssSite.create (メタ情報のみ保存)
    R-->>U: 登録完了 (Turbo redirect)

    Note over U,DB: 記事一覧表示（即座にDB結果を返す + バックグラウンド同期）
    U->>R: GET /articles
    R->>DB: SELECT ... ORDER BY published_at DESC LIMIT 20
    DB-->>R: 記事データ（既存）
    R-->>U: 記事一覧ページ（即座に表示）
    R->>Q: FeedSyncJob.perform_later(user_id)

    Note over Q,Ext: バックグラウンドでフィード同期
    loop 各登録RSSサイト（error_count ≤ MAX_ERROR_COUNT）
        Q->>Ext: HTTP GET (RSS XML) + If-None-Match / If-Modified-Since
        alt 200 OK（更新あり）
            Ext-->>Q: XML Response + ETag / Last-Modified
            Q->>DB: Article.upsert_all + RssSite更新（etag, last_modified, error_count=0）
            Q->>WS: Turbo Stream broadcast（新着記事を追加）
        else 304 Not Modified（更新なし）
            Ext-->>Q: 304
            Note over Q: スキップ（パース不要）
        else エラー（4xx/5xx/タイムアウト）
            Ext-->>Q: Error
            Q->>DB: RssSite更新（error_count++, last_error_at）
        end
    end

    Note over U,WS: リアルタイム新着記事反映
    WS-->>U: Turbo Stream（新着記事をDOMに追加）

    Note over U,DB: 無限スクロール（追加読み込み）
    U->>R: GET /articles?cursor=xxx
    R->>DB: SELECT ... WHERE (published_at, id) < cursor LIMIT 20
    DB-->>R: 記事データ
    R-->>U: Turbo Frame (記事リスト追加)
```

### ディレクトリ構成（主要部分）

```
myrss/
├── app/
│   ├── controllers/
│   │   ├── application_controller.rb
│   │   ├── articles_controller.rb
│   │   ├── categories_controller.rb
│   │   ├── rss_sites_controller.rb
│   │   └── sessions_controller.rb
│   ├── models/
│   │   ├── article.rb
│   │   ├── categorization.rb
│   │   ├── category.rb
│   │   ├── rss_site.rb
│   │   └── user.rb
│   ├── services/
│   │   ├── feed_parser.rb
│   │   ├── feed_sync_service.rb
│   │   └── url_validator.rb
│   ├── jobs/
│   │   └── feed_sync_job.rb
│   ├── channels/
│   │   ├── application_cable/
│   │   │   └── connection.rb
│   │   └── articles_channel.rb
│   ├── views/
│   │   ├── articles/
│   │   │   ├── index.html.erb
│   │   │   └── _article.html.erb
│   │   ├── rss_sites/
│   │   │   ├── index.html.erb
│   │   │   └── _rss_site.html.erb
│   │   ├── categories/
│   │   │   └── index.html.erb
│   │   ├── sessions/
│   │   │   └── new.html.erb
│   │   └── layouts/
│   │       └── application.html.erb
│   └── javascript/
│       └── controllers/
│           └── infinite_scroll_controller.js
├── db/
│   └── migrate/
├── config/
├── supabase/
│   └── config.toml
├── docker-compose.yml
├── Dockerfile
└── Gemfile
```

### 開発環境の起動フロー

Supabase CLI がPostgreSQLを含むSupabaseスタック全体を管理し、Docker ComposeはRailsアプリのみを管理する。

```bash
cd myrss
npx supabase start          # Supabaseスタック起動（PostgreSQL :54322, Studio :54323）
bin/setup_test_db            # テストDB作成（初回のみ）
docker compose up web        # Railsアプリ起動（:3000）
```

- Supabase Studio: http://localhost:54323（テーブル・RLSポリシーのGUI管理）
- RailsコンテナからSupabase DBへの接続: `host.docker.internal:54322` 経由
- 開発用DB: `postgres`（Supabaseデフォルト）
- テスト用DB: `myrss_test`（`bin/setup_test_db` で作成）

## コンポーネントとインターフェース

### 0. SessionsController

Google OAuth 2.0認証のコールバック処理とセッション管理を担当する。

```ruby
# app/controllers/sessions_controller.rb
class SessionsController < ApplicationController
  skip_before_action :require_login, only: [:new, :create, :failure]

  # GET /login
  # ログインページを表示する
  def new; end

  # GET /auth/google_oauth2/callback
  # Google認証成功時のコールバック
  # OmniAuthから受け取ったauth情報でユーザーを検索または作成し、セッションを開始する
  # セッション固定攻撃対策: ログイン成功時に reset_session を実行してからセッションIDを再生成する
  def create; end

  # DELETE /logout
  # セッションを破棄し、ログインページにリダイレクトする
  def destroy; end

  # GET /auth/failure
  # Google認証失敗時のハンドリング
  def failure; end
end
```

### 0.5. ApplicationController（認証フィルター）

```ruby
# app/controllers/application_controller.rb
class ApplicationController < ActionController::Base
  protect_from_forgery with: :exception
  before_action :require_login
  around_action :set_rls_context

  private

  def require_login
    redirect_to login_path unless current_user
  end

  def current_user
    @current_user ||= User.find_by(id: session[:user_id])
  end
  helper_method :current_user

  # Supabase RLS コンテキストを設定する
  # リクエストごとにトランザクション内で SET LOCAL を実行し、
  # PostgreSQL の RLS ポリシーがユーザーを識別できるようにする
  def set_rls_context(&block)
    if current_user
      ApplicationRecord.connection.exec_query(
        "SELECT set_config('app.current_user_id', $1, true)",
        "RLS",
        [current_user.id.to_s]
      )
    end
    yield
  end

  # 全リソース操作で current_user スコープも併用し、IDOR を防止する（多層防御）
  # 例: current_user.rss_sites.find(params[:id])
  # RLS がDBレベルで強制し、Rails スコープがアプリレベルで二重チェックする
end
```

### 1. ArticlesController

記事一覧表示と全文検索を担当する。アクセス時にバックグラウンドでフィード同期ジョブをキックする。

```ruby
# app/controllers/articles_controller.rb
class ArticlesController < ApplicationController
  # GET /articles
  # パラメータ:
  #   cursor: String (optional) - カーソルベースページングの基準ID
  #   category_id: Integer (optional) - カテゴリでフィルタリング
  # レスポンス:
  #   通常リクエスト: DB既存データを即座に返し、FeedSyncJobをキック
  #   Turbo Frameリクエスト: 追加記事のパーシャル（ジョブキックなし）
  def index; end
end
```

### 2. RssSitesController

RSSサイトの登録・一覧・削除を担当する。

```ruby
# app/controllers/rss_sites_controller.rb
class RssSitesController < ApplicationController
  # GET /rss_sites
  # パラメータ:
  #   cursor: String (optional) - カーソルベースページングの基準ID
  def index; end

  # GET /rss_sites/new
  def new; end

  # POST /rss_sites
  # パラメータ:
  #   rss_site: { url: String, category_ids: [Integer] }
  #   params.expect(rss_site: [:url, category_ids: []])
  # 成功時: RSSサイト一覧にリダイレクト
  # 失敗時: newテンプレートを再表示（エラーメッセージ付き）
  def create; end

  # DELETE /rss_sites/:id
  # 成功時: RSSサイト一覧にリダイレクト
  # 失敗時: エラーメッセージを表示
  def destroy; end
end
```

### 2.5. CategoriesController

カテゴリの作成・一覧・削除を担当する。

```ruby
# app/controllers/categories_controller.rb
class CategoriesController < ApplicationController
  # GET /categories
  # カテゴリ一覧を表示する（所属RSSサイト数を含む）
  def index; end

  # POST /categories
  # パラメータ:
  #   category: { name: String }
  #   params.expect(category: [:name])
  # 成功時: カテゴリ一覧にリダイレクト
  # 失敗時: エラーメッセージを表示
  def create; end

  # DELETE /categories/:id
  # カテゴリを削除する（中間テーブルのみ削除、RSSサイトは残す）
  def destroy; end
end
```

### 2.6. UrlValidator サービス

URLのセキュリティバリデーションを担当するサービスオブジェクト。
FeedParser実行前に呼び出し、SSRF（Server-Side Request Forgery）を防止する。

```ruby
# app/services/url_validator.rb
class UrlValidator
  # URLの安全性を検証する
  # @param url [String] 検証対象のURL
  # @return [String] 安全なIPアドレス（DNS Rebinding防止のため、解決済みIPを返す）
  # @raise [UrlValidator::InvalidSchemeError] http/https以外のスキーム
  # @raise [UrlValidator::PrivateAddressError] プライベートIPアドレスに解決される場合
  #
  # 検証項目:
  # 1. URLの形式が有効であること（URI.parse可能）
  # 2. スキームが http または https であること
  # 3. ホスト名がプライベートIPアドレスに解決されないこと
  #    - 127.0.0.0/8 (loopback)
  #    - 10.0.0.0/8 (private)
  #    - 172.16.0.0/12 (private)
  #    - 192.168.0.0/16 (private)
  #    - 169.254.0.0/16 (link-local)
  #    - ::1 (IPv6 loopback)
  #    - fc00::/7 (IPv6 unique local)
  #    Resolv.getaddresses でDNS解決し、IPAddr で範囲チェックする
  #
  # DNS Rebinding対策:
  #   DNS解決したIPアドレスを返し、FeedParserはこのIPアドレスを直接使用して
  #   HTTPリクエストを行う（Hostヘッダーは元のホスト名を設定）。
  #   これにより、バリデーション後にDNSが変更されても安全性を維持する。
  def self.validate!(url); end
end
```

### 3. FeedParser サービス

RSSフィードの取得と解析を担当するサービスオブジェクト。条件付きリクエスト（ETag / Last-Modified）に対応する。
FeedParser実行前に必ずUrlValidatorによるバリデーションを通す。

```ruby
# app/services/feed_parser.rb
class FeedParser
  Result = Data.define(:site_title, :site_description, :articles, :etag, :last_modified)
  ArticleData = Data.define(:title, :url, :published_at, :summary)

  # RSSフィードを取得・解析する
  # @param url [String] RSSフィードのURL
  # @param etag [String, nil] 前回取得時のETag（条件付きリクエスト用）
  # @param last_modified [String, nil] 前回取得時のLast-Modified（条件付きリクエスト用）
  # @param resolved_ip [String, nil] UrlValidatorで解決済みのIPアドレス（DNS Rebinding防止）
  # @return [Result, nil] パース結果。304 Not Modifiedの場合はnilを返す
  # @raise [FeedParser::FetchError] HTTP取得失敗時
  # @raise [FeedParser::ParseError] XML解析失敗時
  #
  # セキュリティ:
  # - resolved_ipが指定された場合、そのIPアドレスに直接接続する（Hostヘッダーは元のホスト名）
  # - パース結果のtitle, summaryはHTMLタグを除去（ActionView::Helpers::SanitizeHelper#strip_tags）してXSSを防止する
  def self.call(url, etag: nil, last_modified: nil, resolved_ip: nil); end
end
```

### 3.5. FeedSyncJob

フィード同期をバックグラウンドで実行するActive Jobクラス。
記事一覧ページアクセス時にキックされ、Webワーカーをブロックしない。

```ruby
# app/jobs/feed_sync_job.rb
class FeedSyncJob < ApplicationJob
  queue_as :default

  # @param user_id [Integer] 対象ユーザーのID
  # FeedSyncService.sync_allを呼び出し、新着記事があればTurbo Streamsでブロードキャストする
  def perform(user_id); end
end
```

### 3.6. FeedSyncService サービス

全登録RSSサイトのフィードを取得し、新規記事をDBに同期するサービスオブジェクト。
FeedSyncJobから呼び出される。
条件付きリクエスト（ETag / Last-Modified）とバックオフ機構に対応する。

```ruby
# app/services/feed_sync_service.rb
class FeedSyncService
  # 連続エラーがこの回数を超えたサイトはフェッチをスキップする
  MAX_ERROR_COUNT = 5

  # 全登録RSSサイトのフィードを取得し、新規記事をDBに同期する
  # - RLSコンテキスト: 処理開始時に SET LOCAL app.current_user_id を設定する
  # - error_count が MAX_ERROR_COUNT を超えたサイトはスキップする
  # - 各サイトのフェッチ時に etag / last_modified を送信し、304の場合はスキップする
  # - フェッチ成功時: etag, last_modified, last_fetched_at を更新し、error_count を0にリセット
  # - フェッチ失敗時: error_count をインクリメントし、last_error_at を記録する
  # - 個別サイトの失敗は無視し、他のサイトの同期を継続する
  # - 新着記事がある場合、Turbo Streamsでブロードキャストする
  # @param user [User] 対象ユーザー
  # @return [Array<Article>] 新着記事の配列
  def self.sync_all(user); end

  # 特定のRSSサイトのフィードを取得し、新規記事をDBに同期する
  # @param rss_site [RssSite] 同期対象のRSSサイト
  # @return [Array<Article>] 新着記事の配列
  def self.sync(rss_site); end
end
```

### 3.7. ArticlesChannel (ActionCable)

新着記事のリアルタイム配信を担当するActionCableチャンネル。

```ruby
# app/channels/application_cable/connection.rb
module ApplicationCable
  class Connection < ActionCable::Connection::Base
    identified_by :current_user

    def connect
      self.current_user = find_verified_user
    end

    private

    def find_verified_user
      user = User.find_by(id: cookies.encrypted[:user_id] || request.session[:user_id])
      user || reject_unauthorized_connection
    end
  end
end
```

```ruby
# app/channels/articles_channel.rb
class ArticlesChannel < ApplicationCable::Channel
  # ユーザー固有のストリームを購読する
  # ストリーム名: "articles:user_#{current_user.id}"
  def subscribed
    stream_from "articles:user_#{current_user.id}"
  end
end
```

### 4. InfiniteScrollController (Stimulus)

無限スクロールのUI制御を担当するStimulusコントローラー。

```javascript
// app/javascript/controllers/infinite_scroll_controller.js
// Stimulus Controller
// Targets:
//   sentinel - スクロール監視用の要素
//   container - 記事リストのコンテナ
// Values:
//   url: String - 次ページ取得用のURL
//   hasMore: Boolean - 追加データの有無
// Actions:
//   IntersectionObserverでsentinelが表示領域に入ったら次ページを取得
```

### 5. カーソルベースページング

```ruby
# app/models/concerns/cursor_pageable.rb
module CursorPageable
  extend ActiveSupport::Concern

  class_methods do
    # カーソルベースでレコードを取得する
    # @param cursor [String, nil] カーソル値（published_at + id の複合キー）
    # @param limit [Integer] 取得件数（デフォルト: 20）
    # @return [ActiveRecord::Relation]
    def cursor_paginate(cursor:, limit: 20); end
  end
end
```

## データモデル

### ER図

```mermaid
erDiagram
    User ||--o{ RssSite : "has many"
    User ||--o{ Category : "has many"
    RssSite ||--o{ Article : "has many (nullify on delete)"
    RssSite }o--o{ Category : "many to many"
    User {
        bigint id PK
        string provider "NOT NULL (google_oauth2)"
        string uid "NOT NULL (Google UID)"
        datetime created_at
        datetime updated_at
    }
    Category {
        bigint id PK
        bigint user_id FK "NOT NULL"
        string name "NOT NULL"
        datetime created_at
        datetime updated_at
    }
    RssSite {
        bigint id PK
        bigint user_id FK "NOT NULL"
        string title "NOT NULL"
        string url "NOT NULL"
        text description
        string etag "条件付きリクエスト用ETag"
        string last_modified "条件付きリクエスト用Last-Modified"
        integer error_count "連続エラー回数（デフォルト: 0）"
        datetime last_error_at "最終エラー発生日時"
        datetime last_fetched_at "最終フィード取得日時"
        datetime created_at
        datetime updated_at
    }
    Article {
        bigint id PK
        bigint rss_site_id FK "NULL許可（サイト削除時にnullify）"
        bigint user_id FK "NOT NULL"
        string title "NOT NULL"
        string url "NOT NULL"
        datetime published_at "NOT NULL"        text summary
        string rss_site_name "配信元サイト名（非正規化）"
        datetime created_at
        datetime updated_at
    }
```

### テーブル定義

#### users テーブル

| カラム | 型 | 制約 | 説明 |
|--------|------|------|------|
| id | bigint | PK, auto increment | 主キー |
| provider | string | NOT NULL | 認証プロバイダー（google_oauth2） |
| uid | string | NOT NULL | Google UID |
| created_at | datetime | NOT NULL | 作成日時 |
| updated_at | datetime | NOT NULL | 更新日時 |

**ユニーク制約**: `(provider, uid)` の複合ユニーク

#### rss_sites テーブル

| カラム | 型 | 制約 | 説明 |
|--------|------|------|------|
| id | bigint | PK, auto increment | 主キー |
| user_id | bigint | FK, NOT NULL | ユーザーへの外部キー |
| title | string | NOT NULL | サイトタイトル |
| url | string | NOT NULL | RSSフィードURL |
| description | text | | サイト説明 |
| etag | string | | 条件付きリクエスト用ETag（レスポンスヘッダーから取得） |
| last_modified | string | | 条件付きリクエスト用Last-Modified（レスポンスヘッダーから取得） |
| error_count | integer | NOT NULL, DEFAULT 0 | 連続フェッチエラー回数 |
| last_error_at | datetime | | 最終エラー発生日時 |
| last_fetched_at | datetime | | 最終フィード取得成功日時 |
| created_at | datetime | NOT NULL | 登録日時 |
| updated_at | datetime | NOT NULL | 更新日時 |

**ユニーク制約**: `(user_id, url)` の複合ユニーク（同一ユーザー内でURLの重複を防止）

#### categories テーブル

| カラム | 型 | 制約 | 説明 |
|--------|------|------|------|
| id | bigint | PK, auto increment | 主キー |
| user_id | bigint | FK, NOT NULL | ユーザーへの外部キー |
| name | string | NOT NULL | カテゴリ名 |
| created_at | datetime | NOT NULL | 作成日時 |
| updated_at | datetime | NOT NULL | 更新日時 |

**ユニーク制約**: `(user_id, name)` の複合ユニーク（同一ユーザー内でカテゴリ名の重複を防止）

#### categorizations テーブル（中間テーブル）

| カラム | 型 | 制約 | 説明 |
|--------|------|------|------|
| id | bigint | PK, auto increment | 主キー |
| rss_site_id | bigint | FK, NOT NULL | RSSサイトへの外部キー |
| category_id | bigint | FK, NOT NULL | カテゴリへの外部キー |
| created_at | datetime | NOT NULL | 作成日時 |

**ユニーク制約**: `(rss_site_id, category_id)` の複合ユニーク

#### articles テーブル

| カラム | 型 | 制約 | 説明 |
|--------|------|------|------|
| id | bigint | PK, auto increment | 主キー |
| rss_site_id | bigint | FK (nullable) | RSSサイトへの外部キー |
| user_id | bigint | FK, NOT NULL | ユーザーへの外部キー |
| title | string | NOT NULL | 記事タイトル |
| url | string | NOT NULL | 記事の元URL |
| published_at | datetime | NOT NULL | 公開日時 |
| summary | text | | 記事概要 |
| rss_site_name | string | | 配信元サイト名（非正規化、サイト削除後も表示用） |
| created_at | datetime | NOT NULL | 作成日時 |
| updated_at | datetime | NOT NULL | 更新日時 |

**ユニーク制約**: `(user_id, url)` の複合ユニーク（同一ユーザー内で記事URLの重複を防止）

### インデックス

```sql
-- usersテーブル: provider + uid のユニーク制約
CREATE UNIQUE INDEX index_users_on_provider_and_uid
  ON users (provider, uid);

-- categoriesテーブル: ユーザーごとのカテゴリ名ユニーク制約
CREATE UNIQUE INDEX index_categories_on_user_id_and_name
  ON categories (user_id, name);

-- categorizationsテーブル: RSSサイトとカテゴリの組み合わせユニーク制約
CREATE UNIQUE INDEX index_categorizations_on_rss_site_id_and_category_id
  ON categorizations (rss_site_id, category_id);

-- カーソルベースページング用（公開日時降順 + ID降順）
CREATE INDEX index_articles_on_published_at_and_id
  ON articles (published_at DESC, id DESC);

-- RSSサイトIDによる検索用
CREATE INDEX index_articles_on_rss_site_id
  ON articles (rss_site_id);

-- 記事URLのユニーク制約（ユーザーごと）
CREATE UNIQUE INDEX index_articles_on_user_id_and_url ON articles (user_id, url);

-- RSSサイトURLのユニーク制約（ユーザーごと）
CREATE UNIQUE INDEX index_rss_sites_on_user_id_and_url ON rss_sites (user_id, url);
```

### Row Level Security (RLS) ポリシー

全テーブルでRLSを有効にし、`app.current_user_id` セッション変数でユーザーを識別する。

```sql
-- RLS を有効化
ALTER TABLE rss_sites ENABLE ROW LEVEL SECURITY;
ALTER TABLE articles ENABLE ROW LEVEL SECURITY;
ALTER TABLE categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE categorizations ENABLE ROW LEVEL SECURITY;

-- rss_sites: 自分のレコードのみ参照・操作可能
CREATE POLICY rss_sites_user_policy ON rss_sites
  USING (user_id = current_setting('app.current_user_id')::bigint);

-- articles: 自分のレコードのみ参照・操作可能
CREATE POLICY articles_user_policy ON articles
  USING (user_id = current_setting('app.current_user_id')::bigint);

-- categories: 自分のレコードのみ参照・操作可能
CREATE POLICY categories_user_policy ON categories
  USING (user_id = current_setting('app.current_user_id')::bigint);

-- categorizations: 自分のRSSサイトに紐づくレコードのみ参照・操作可能
CREATE POLICY categorizations_user_policy ON categorizations
  USING (rss_site_id IN (
    SELECT id FROM rss_sites
    WHERE user_id = current_setting('app.current_user_id')::bigint
  ));
```

> **注記**: Railsのマイグレーションやバックグラウンドジョブ（FeedSyncJob）では、RLSをバイパスする必要がある。Supabase CLIのローカル環境ではデフォルトの `postgres` ユーザーがスーパーユーザーであるため、マイグレーションはそのまま実行可能。バックグラウンドジョブでは処理対象ユーザーの `app.current_user_id` を `SET LOCAL` で設定してからDB操作を行う。


## 正確性プロパティ (Correctness Properties)

*プロパティとは、システムの全ての有効な実行において真であるべき特性や振る舞いのことである。プロパティは、人間が読める仕様と機械的に検証可能な正確性保証の橋渡しとなる。*

### Property 1: Google認証によるユーザー作成の冪等性

*任意の* 有効なGoogle認証情報（provider, uid）に対して、同じ認証情報で複数回ログインした場合、データベース内のユーザーレコード数は常に1であること。

**Validates: Requirements 1.3, 1.4**

### Property 2: 未認証ユーザーのアクセス拒否

*任意の* 保護されたページのURLに対して、未ログイン状態でアクセスした場合、ログインページにリダイレクトされること。

**Validates: Requirements 1.7**

### Property 3: 有効なRSSサイト登録によるDB保存

*任意の* 有効なRSSフィードURLに対して、RssSiteの作成が成功した場合、データベースにそのURLを持つレコードが存在し、レコード数が1つ増加していること。

**Validates: Requirements 2.1**

### Property 4: 無効なURL入力の拒否

*任意の* 無効な形式の文字列（空文字、スキームなし、不正文字を含むURLなど）に対して、RssSiteのバリデーションが失敗し、データベースにレコードが追加されないこと。

**Validates: Requirements 2.4**

### Property 5: プライベートIPアドレスへのリクエスト拒否（SSRF防止）

*任意の* プライベートIPアドレス（127.0.0.0/8, 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16, ::1等）に解決されるホスト名を含むURLに対して、UrlValidatorがバリデーションエラーを返し、FeedParserが実行されないこと。

**Validates: Requirements 2.6**

### Property 6: 重複URL登録の拒否

*任意の* URLに対して、同じURLで2回RssSiteの作成を試みた場合、2回目の作成が失敗し、データベース内のそのURLを持つレコード数が1のままであること。

**Validates: Requirements 2.7**

### Property 7: カーソルベースページングの正確性

*任意の* レコードセットに対して、カーソルベースページングで全ページを順次取得した場合、(a) 各ページ内のレコードはソート順（降順）を維持し、(b) ページ間でレコードの重複がなく、(c) 全ページのレコードを結合すると元の全レコードセットと一致すること。

**Validates: Requirements 3.1, 3.6, 4.2, 6.3**

### Property 8: リソースの認可チェック（IDOR防止 + RLS）

*任意の* ユーザーAとユーザーBに対して、ユーザーAがユーザーBのRSSサイト・カテゴリ・記事にアクセスまたは操作を試みた場合、(a) Rails側の `current_user` スコープでアクセスが拒否され、(b) RLSポリシーによりDBレベルでもデータが返されないこと。

**Validates: 設計方針（IDOR防止 + RLS）**

### Property 9: RSSサイト削除時の記事保持

*任意の* RSSサイトとそれに紐づく記事セットに対して、RSSサイトを削除した場合、(a) 全ての関連記事がデータベースに残存し、(b) それらの記事の `rss_site_id` が `null` になっていること。

**Validates: Requirements 4.4**

### Property 10: カテゴリ削除時のRSSサイト保持

*任意の* カテゴリとそれに紐づくRSSサイトセットに対して、カテゴリを削除した場合、(a) 全ての関連RSSサイトがデータベースに残存し、(b) 中間テーブル（categorizations）の関連レコードのみが削除されていること。

**Validates: Requirements 5.5**

### Property 11: フィードパースの正確性

*任意の* 有効なRSS 2.0またはAtomフィードXMLに対して、パース結果の各記事がタイトル、URL、公開日時、概要のフィールドを持つこと。

**Validates: Requirements 6.1, 6.2**

### Property 12: フィードパースのラウンドトリップ

*任意の* 有効なフィードXMLに対して、パースして得られたデータを再度XMLとして出力し、再パースした結果が元のパース結果と同等のデータを生成すること。

**Validates: Requirements 6.4**

### Property 13: 条件付きリクエストによる304処理

*任意の* RSSサイトに対して、フィードが更新されていない場合（304 Not Modified）、(a) 記事データの追加・更新が行われず、(b) RSSサイトの etag / last_modified が変更されないこと。

**Validates: 設計方針（外部サーバー負荷軽減）**

### Property 14: バックオフ機構によるフェッチ自動停止

*任意の* RSSサイトに対して、error_count が MAX_ERROR_COUNT を超えた場合、FeedSyncService.sync_all がそのサイトのフェッチをスキップすること。

**Validates: 設計方針（バックオフ機構）**

## エラーハンドリング

### フィード取得エラー

| エラー種別 | 原因 | 対応 |
|-----------|------|------|
| `FeedParser::FetchError` | HTTP通信失敗（タイムアウト、DNS解決失敗、4xx/5xx） | ユーザーにエラーメッセージを表示し、RSSサイトを保存しない |
| `FeedParser::ParseError` | XML解析失敗（不正なXML、未対応フォーマット） | ユーザーにエラーメッセージを表示し、RSSサイトを保存しない |

### フィード同期エラー（バックオフ機構）

| 状態 | 条件 | 対応 |
|------|------|------|
| 正常 | error_count = 0 | 通常通りフェッチする |
| エラー蓄積中 | 0 < error_count ≤ MAX_ERROR_COUNT | フェッチを試行し、失敗時にerror_countをインクリメント |
| 自動停止 | error_count > MAX_ERROR_COUNT | フェッチをスキップする。RSSサイト管理画面でエラー状態を表示する |
| 復帰 | 自動停止中のサイトのフェッチが成功 | error_countを0にリセットし、通常状態に戻る |

### バリデーションエラー

| エラー種別 | 原因 | 対応 |
|-----------|------|------|
| URL形式不正 | 無効なURL形式 | フォームにバリデーションエラーを表示 |
| URL重複 | 既に登録済みのURL | フォームに重複エラーを表示 |
| `UrlValidator::InvalidSchemeError` | http/https以外のスキーム | フォームにスキームエラーを表示 |
| `UrlValidator::PrivateAddressError` | プライベートIPアドレスへの解決 | フォームにSSRF防止エラーを表示 |

### 削除エラー

| エラー種別 | 原因 | 対応 |
|-----------|------|------|
| 削除失敗 | DB制約違反、接続エラー等 | flashメッセージでエラーを表示、トランザクションをロールバック |

### HTTP通信設定

```ruby
# Faradayの設定（条件付きリクエスト対応）
Faraday.new do |f|
  f.options.timeout = 10        # 読み取りタイムアウト: 10秒
  f.options.open_timeout = 5    # 接続タイムアウト: 5秒
end

# 条件付きリクエストのヘッダー例
# If-None-Match: "etag_value"        ← 前回レスポンスのETag
# If-Modified-Since: "last_modified" ← 前回レスポンスのLast-Modified
# → 更新がない場合、サーバーは 304 Not Modified を返す
```

## テスト戦略

### テストフレームワーク

- **ユニットテスト**: RSpec
- **プロパティベーステスト**: RSpec + `rspec-property` gem（または `propcheck` gem）
- **システムテスト**: RSpec + Capybara（必要に応じて）

### テストの二重アプローチ

ユニットテストとプロパティベーステストは相補的であり、両方が必要である。

**ユニットテスト**（具体的な例とエッジケース）:
- RSSサイト登録の正常系・異常系の具体例
- フィード取得失敗時のエラーハンドリング
- 不正なXMLの解析エラー
- UIコンポーネントの表示確認（記事一覧の表示項目、リンクのtarget属性等）

**プロパティベーステスト**（全入力に対する普遍的プロパティ）:
- 各プロパティテストは最低10回のイテレーションで実行する
- 各テストは設計書のプロパティ番号を参照するコメントを含める
- タグ形式: `Feature: rss-reader, Property {番号}: {プロパティ名}`
- 各正確性プロパティは1つのプロパティベーステストで実装する

### プロパティテストの実装方針

| Property | テスト概要 | ジェネレータ |
|----------|-----------|-------------|
| Property 1 | 同一Google認証で複数回ログイン → ユーザー数1確認 | Google認証情報の生成 |
| Property 2 | 未ログインで保護ページアクセス → リダイレクト確認 | 保護ページURLの生成 |
| Property 3 | 有効URL → DB保存確認 | 有効なURL文字列の生成 |
| Property 4 | 無効URL → バリデーション失敗確認 | 無効な文字列の生成（空文字、スキームなし等） |
| Property 5 | プライベートIP URL → バリデーション失敗確認 | プライベートIPアドレスに解決されるURLの生成 |
| Property 6 | 同一URL2回登録 → 2回目失敗確認 | 任意のURL文字列の生成 |
| Property 7 | 全ページ取得 → 順序・重複なし・完全性確認 | ランダムなレコードセットの生成 |
| Property 8 | 他ユーザーリソースへのアクセス → Railsスコープ+RLSで拒否確認 | 2ユーザー + リソースの生成 |
| Property 9 | サイト削除 → 記事残存・FK null確認 | RSSサイト + 記事セットの生成 |
| Property 10 | カテゴリ削除 → RSSサイト残存・中間テーブルのみ削除確認 | カテゴリ + RSSサイトセットの生成 |
| Property 11 | フィードXMLパース → 必須フィールド存在確認 | 有効なRSS 2.0/Atom XMLの生成 |
| Property 12 | パース→出力→再パース → 同等性確認 | 有効なフィードXMLの生成 |
| Property 13 | 304レスポンス時 → 記事追加なし・etag/last_modified不変確認 | RSSサイト + 304レスポンスの生成 |
| Property 14 | error_count > MAX → フェッチスキップ確認 | error_countが閾値超のRSSサイトの生成 |
