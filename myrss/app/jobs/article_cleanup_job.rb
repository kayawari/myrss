# frozen_string_literal: true

class ArticleCleanupJob < ApplicationJob
  queue_as :default

  # @param user_id [Integer] target user ID
  def perform(user_id)
    user = User.find_by(id: user_id)
    return unless user

    ArticleCleanupService.cleanup(user)
  end
end
