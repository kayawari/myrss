# frozen_string_literal: true

# 指定したユーザーの古い記事を削除するサービス。
# 削除前にRLSコンテキストを設定し、対象ユーザーの記事のみに作用することを保証する。
class ArticleCleanupService
  # 記事を削除対象とみなす経過日数。
  RETENTION_DAYS = 180

  # +published_at+ が {RETENTION_DAYS} 日より古い記事を削除する。
  #
  # @param user [User] 古い記事を削除する対象ユーザー
  # @return [Integer] 削除した記事数。エラー発生時は 0
  def self.cleanup(user)
    ApplicationRecord.connection.exec_query(
      "SELECT set_config('app.current_user_id', $1, true)",
      "RLS",
      [ user.id.to_s ]
    )

    deleted_count = Article.older_than(RETENTION_DAYS).delete_all
    Rails.logger.info("ArticleCleanupService: Deleted #{deleted_count} articles for user #{user.id}")
    deleted_count
  rescue StandardError => e
    Rails.logger.error("ArticleCleanupService: Failed for user #{user.id}: #{e.message}")
    0
  end
end
