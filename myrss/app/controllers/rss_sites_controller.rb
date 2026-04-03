class RssSitesController < ApplicationController
  # GET /rss_sites
  def index
    @rss_sites = current_user.rss_sites
      .includes(:categories)
      .cursor_paginate(cursor: params[:cursor], limit: 20)
  end

  # GET /rss_sites/new
  def new
    @rss_site = current_user.rss_sites.build
    @categories = current_user.categories
  end

  # POST /rss_sites
  def create
    rss_site_params = params.expect(rss_site: [:url, category_ids: []])
    url = rss_site_params[:url]
    category_ids = Array(rss_site_params[:category_ids]).reject(&:blank?)

    # Validate URL security (SSRF prevention)
    resolved_ip = UrlValidator.validate!(url)

    # Fetch and parse feed to get metadata
    result = FeedParser.call(url, resolved_ip: resolved_ip)
    raise FeedParser::FetchError, "フィードを取得できませんでした" if result.nil?

    @rss_site = current_user.rss_sites.build(
      url: url,
      title: result.site_title.presence || url,
      description: result.site_description
    )

    if category_ids.any?
      categories = current_user.categories.where(id: category_ids)
      @rss_site.categories = categories
    end

    if @rss_site.save
      redirect_to rss_sites_path, notice: "RSSサイトを登録しました"
    else
      @categories = current_user.categories
      render :new, status: :unprocessable_entity
    end
  rescue UrlValidator::InvalidSchemeError, UrlValidator::PrivateAddressError => e
    @rss_site = current_user.rss_sites.build(url: url)
    @rss_site.errors.add(:url, e.message)
    @categories = current_user.categories
    render :new, status: :unprocessable_entity
  rescue FeedParser::FetchError, FeedParser::ParseError => e
    @rss_site = current_user.rss_sites.build(url: url)
    @rss_site.errors.add(:base, e.message)
    @categories = current_user.categories
    render :new, status: :unprocessable_entity
  end

  # DELETE /rss_sites/:id
  def destroy
    rss_site = current_user.rss_sites.find(params[:id])
    rss_site.destroy!
    redirect_to rss_sites_path, notice: "RSSサイトを削除しました"
  rescue ActiveRecord::RecordNotFound
    redirect_to rss_sites_path, alert: "RSSサイトが見つかりません"
  rescue ActiveRecord::RecordNotDestroyed
    redirect_to rss_sites_path, alert: "RSSサイトの削除に失敗しました"
  end
end
