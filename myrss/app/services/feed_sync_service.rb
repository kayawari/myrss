# frozen_string_literal: true

class FeedSyncService
  MAX_ERROR_COUNT = 5

  # Sync all RSS feeds for a user.
  # Skips sites with error_count > MAX_ERROR_COUNT.
  # Individual site failures are ignored so other sites continue syncing.
  # @param user [User] target user
  # @return [Array<Article>] newly created articles
  def self.sync_all(user)
    # Set RLS context for this user
    ApplicationRecord.connection.exec_query(
      "SELECT set_config('app.current_user_id', $1, true)",
      "RLS",
      [user.id.to_s]
    )

    new_articles = []

    user.rss_sites.where("error_count <= ?", MAX_ERROR_COUNT).find_each do |rss_site|
      articles = sync(rss_site)
      new_articles.concat(articles)
    rescue StandardError => e
      Rails.logger.error("FeedSyncService: Failed to sync #{rss_site.url}: #{e.message}")
    end

    broadcast_new_articles(user, new_articles) if new_articles.any?
    new_articles
  end

  # Sync a single RSS site's feed.
  # @param rss_site [RssSite] target RSS site
  # @return [Array<Article>] newly created articles
  def self.sync(rss_site)
    resolved_ip = UrlValidator.validate!(rss_site.url)

    result = FeedParser.call(
      rss_site.url,
      etag: rss_site.etag,
      last_modified: rss_site.last_modified,
      resolved_ip: resolved_ip
    )

    # 304 Not Modified - no updates
    if result.nil?
      rss_site.update!(last_fetched_at: Time.current)
      return []
    end

    new_articles = upsert_articles(rss_site, result)

    rss_site.update!(
      etag: result.etag,
      last_modified: result.last_modified,
      last_fetched_at: Time.current,
      error_count: 0
    )

    new_articles
  rescue UrlValidator::InvalidSchemeError, UrlValidator::PrivateAddressError,
         FeedParser::FetchError, FeedParser::ParseError => e
    increment_error(rss_site, e)
    []
  end

  class << self
    private

    def upsert_articles(rss_site, result)
      return [] if result.articles.blank?

      now = Time.current
      records = result.articles.map do |article_data|
        {
          rss_site_id: rss_site.id,
          user_id: rss_site.user_id,
          title: article_data.title.to_s.truncate(255),
          url: article_data.url,
          published_at: article_data.published_at,
          summary: article_data.summary,
          rss_site_name: rss_site.title,
          created_at: now,
          updated_at: now
        }
      end

      result_rows = Article.upsert_all(
        records,
        unique_by: %i[user_id url],
        returning: %w[id]
      )

      Article.where(id: result_rows.rows.flatten)
    end

    def increment_error(rss_site, error)
      rss_site.update!(
        error_count: rss_site.error_count + 1,
        last_error_at: Time.current
      )
      Rails.logger.error("FeedSyncService: Error syncing #{rss_site.url}: #{error.message}")
    end

    # 新しい記事をTurbo Streamsで該当ユーザーにリアルタイム配信する。
    # ユーザー固有のチャンネル "articles:user_{id}" に対して、
    # 各記事のHTMLパーシャルを先頭に追加（prepend）する形でブロードキャストする。
    # ブロードキャスト中にエラーが発生しても、例外を握りつぶしてログに記録するだけで
    # 呼び出し元には影響を与えない。
    #
    # @param user [User] 配信対象のユーザー
    # @param articles [Array<Article>] 新しく作成された記事の配列
    def broadcast_new_articles(user, articles)
      articles.each do |article|
        Turbo::StreamsChannel.broadcast_prepend_to(
          "articles:user_#{user.id}",
          target: "articles",
          partial: "articles/article",
          locals: { article: article }
        )
      end
    rescue StandardError => e
      Rails.logger.error("FeedSyncService: Broadcast failed: #{e.message}")
    end
  end
end
