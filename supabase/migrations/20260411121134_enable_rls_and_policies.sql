ALTER TABLE articles ENABLE ROW LEVEL SECURITY;
ALTER TABLE categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE categorizations ENABLE ROW LEVEL SECURITY;
ALTER TABLE rss_sites ENABLE ROW LEVEL SECURITY;

CREATE POLICY articles_user_policy ON articles
    USING (user_id = (current_setting('app.current_user_id'::text))::bigint)
    WITH CHECK (user_id = (current_setting('app.current_user_id'::text))::bigint);

CREATE POLICY categories_user_policy ON categories
    USING (user_id = (current_setting('app.current_user_id'::text))::bigint)
    WITH CHECK (user_id = (current_setting('app.current_user_id'::text))::bigint);

CREATE POLICY categorizations_user_policy ON categorizations
    USING (rss_site_id IN (
        SELECT id FROM rss_sites
        WHERE user_id = (current_setting('app.current_user_id'::text))::bigint
    ))
    WITH CHECK (rss_site_id IN (
        SELECT id FROM rss_sites
        WHERE user_id = (current_setting('app.current_user_id'::text))::bigint
    ));

CREATE POLICY rss_sites_user_policy ON rss_sites
    USING (user_id = (current_setting('app.current_user_id'::text))::bigint)
    WITH CHECK (user_id = (current_setting('app.current_user_id'::text))::bigint);
