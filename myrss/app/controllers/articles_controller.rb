# frozen_string_literal: true

class ArticlesController < ApplicationController
  # GET /articles
  # Normal request: return DB articles + kick FeedSyncJob
  # Turbo Stream request (pagination): append articles + replace sentinel
  # Optional category_id param for filtering
  def index
    scope = current_user.articles.includes(:rss_site)

    if params[:category_id].present?
      scope = scope.joins(rss_site: :categorizations)
                   .where(categorizations: { category_id: params[:category_id] })
    end

    @articles = scope.cursor_paginate(cursor: params[:cursor], limit: 20)
    @categories = current_user.categories.order(:name)
    @selected_category_id = params[:category_id]

    if @articles.any?
      @next_cursor = Article.encode_cursor(@articles.last)
    end

    @has_more = @articles.size == 20

    respond_to do |format|
      format.turbo_stream # pagination via infinite scroll
      format.html do
        // フィードの更新
        FeedSyncJob.perform_later(current_user.id)
        // 古い記事の削除
        ArticleCleanupJob.perform_later(current_user.id)
      end
    end
  end
end
