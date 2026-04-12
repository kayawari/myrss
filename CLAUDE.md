# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Commands

### Development
- `bin/setup` — Install dependencies and prepare database (interactive)
- `bin/dev` — Start Supabase + Rails via Docker Compose
- `docker compose up web` — Run Rails app only

### Testing
- `bundle exec rspec` — Run full test suite
- `bundle exec rspec spec/models/article_spec.rb` — Run a single file
- `bundle exec rspec spec/models/article_spec.rb:10` — Run a single test by line number
- `bundle exec rspec spec/models/article_spec.rb:10 --seed 12345` — Reproducible randomization (important for property-based tests)

### Code Quality
- `bin/rubocop` — Ruby linting (rubocop-rails-omakase)
- `bin/brakeman` — Static security analysis
- `bin/bundler-audit` — Gem vulnerability scan
- `bin/ci` — Full CI pipeline (setup, lint, security, tests)

### Database
- `bin/rails db:prepare` — Create/load/migrate database
- `bin/rails db:migrate` — Run pending migrations

Schema format is `db/structure.sql` (not `schema.rb`). See **Schema Management** section for details.

## Architecture

MyRSS is a personal RSS reader built with Rails 8.1, Hotwire, and PostgreSQL with Row-Level Security (RLS). All user data is isolated at the database level.

### Key Data Flow

1. **Feed Subscription**: User adds RSS URL → `RssSite` created → `FeedSyncJob` enqueued
2. **Feed Sync** (background): `FeedSyncJob` → `UrlValidator` (SSRF check) → `FeedParser` (Feedjira + HTTP conditional requests) → upsert `Article` records → Turbo Stream broadcast to browser
3. **Article Reading**: Cursor-based pagination (`timestamp:id` composite cursor) with infinite scroll via Turbo Streams
4. **Real-Time Updates**: ActionCable (`solid_cable`) + Turbo Streams broadcast to `"articles:user_#{user.id}"` channel

### Authentication & Security

- Google OAuth 2.0 only via OmniAuth (`config/initializers/omniauth.rb`)
- Session-based (`session[:user_id]`), validated in `ApplicationController#authenticate_user!`
- **PostgreSQL RLS**: All models operate under `app.current_user_id` config variable, set in `ApplicationController#set_rls_context`. Never bypass this.
- **SSRF prevention**: `UrlValidator` blocks private IPs and performs DNS resolution checks before fetching any URL

### Models

- `User` → has many `RssSite`, `Category`, `Article`
- `RssSite` → has many `Article`; belongs to many `Category` through `Categorization`
- `Article` → belongs to `User` and `RssSite`; cursor pagination via `CursorPageable` concern
- `FeedSyncJob` respects `error_count` threshold (max 5 failures per site)

### Solid Stack (Database-Backed)

Rails 8's database-backed services are used throughout:
- `solid_queue` — Background jobs (`FeedSyncJob`)
- `solid_cable` — ActionCable WebSocket backend
- `solid_cache` — Rails cache store

### Schema Management

Uses `db/structure.sql` (not `schema.rb`) because PostgreSQL RLS policies must be captured. Run `bin/rails db:migrate` to update; never manually edit `structure.sql`.

### Testing Approach

- **RSpec** with FactoryBot factories in `spec/factories/`
- **Property-based tests** (Rantly) for feed parsing, cursor pagination, IDOR prevention, and unauthenticated access — see `spec/services/` and `spec/controllers/`
- RLS is exercised in tests via the `RlsHelper` in `spec/support/`
- Transactional fixtures: each test rolls back after completion

### Asset Pipeline

Uses **Propshaft** + **Importmap** (no Node bundler). JavaScript lives in `app/javascript/` as Stimulus controllers.
