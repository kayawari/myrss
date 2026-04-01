-- ===========================================
-- Row Level Security (RLS) の有効化
-- ===========================================
ALTER TABLE rss_sites ENABLE ROW LEVEL SECURITY;
ALTER TABLE articles ENABLE ROW LEVEL SECURITY;
ALTER TABLE categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE categorizations ENABLE ROW LEVEL SECURITY;

-- ===========================================
-- RLS ポリシーの作成
-- app.current_user_id セッション変数でユーザーを識別
-- ===========================================

-- rss_sites: 自分のレコードのみ参照・操作可能
CREATE POLICY rss_sites_user_policy ON rss_sites
  FOR ALL
  USING (user_id = current_setting('app.current_user_id')::bigint)
  WITH CHECK (user_id = current_setting('app.current_user_id')::bigint);

-- articles: 自分のレコードのみ参照・操作可能
CREATE POLICY articles_user_policy ON articles
  FOR ALL
  USING (user_id = current_setting('app.current_user_id')::bigint)
  WITH CHECK (user_id = current_setting('app.current_user_id')::bigint);

-- categories: 自分のレコードのみ参照・操作可能
CREATE POLICY categories_user_policy ON categories
  FOR ALL
  USING (user_id = current_setting('app.current_user_id')::bigint)
  WITH CHECK (user_id = current_setting('app.current_user_id')::bigint);

-- categorizations: 自分のRSSサイトに紐づくレコードのみ参照・操作可能
CREATE POLICY categorizations_user_policy ON categorizations
  FOR ALL
  USING (rss_site_id IN (
    SELECT id FROM rss_sites
    WHERE user_id = current_setting('app.current_user_id')::bigint
  ))
  WITH CHECK (rss_site_id IN (
    SELECT id FROM rss_sites
    WHERE user_id = current_setting('app.current_user_id')::bigint
  ));
