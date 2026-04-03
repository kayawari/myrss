# frozen_string_literal: true

class FeedParser
  class FetchError < StandardError; end
  class ParseError < StandardError; end

  Result = Data.define(:site_title, :site_description, :articles, :etag, :last_modified)
  ArticleData = Data.define(:title, :url, :published_at, :summary)

  # Fetch and parse an RSS/Atom feed.
  # @param url [String] RSS feed URL
  # @param etag [String, nil] previous ETag for conditional request
  # @param last_modified [String, nil] previous Last-Modified for conditional request
  # @param resolved_ip [String, nil] resolved IP from UrlValidator (DNS Rebinding prevention)
  # @return [Result, nil] parsed result, or nil if 304 Not Modified
  # @raise [FetchError] on HTTP fetch failure
  # @raise [ParseError] on XML parse failure
  def self.call(url, etag: nil, last_modified: nil, resolved_ip: nil)
    response = fetch(url, etag: etag, last_modified: last_modified, resolved_ip: resolved_ip)
    return nil if response.status == 304

    parse(response)
  rescue Faraday::Error => e
    raise FetchError, "Failed to fetch feed: #{e.message}"
  end

  class << self
    private

    def fetch(url, etag:, last_modified:, resolved_ip:)
      uri = URI.parse(url)
      conn = build_connection(uri, resolved_ip)

      conn.get(uri.request_uri) do |req|
        req.headers["If-None-Match"] = etag if etag.present?
        req.headers["If-Modified-Since"] = last_modified if last_modified.present?
        req.headers["User-Agent"] = "MyRSS Reader/1.0"
      end
    end

    def build_connection(uri, resolved_ip)
      base_url = if resolved_ip && uri.scheme == "http"
        # Connect directly to the resolved IP for HTTP (DNS Rebinding prevention)
        "#{uri.scheme}://#{resolved_ip}:#{uri.port}"
      else
        # For HTTPS, use the original hostname to ensure proper SNI/certificate verification
        # DNS Rebinding risk is mitigated by UrlValidator's pre-check
        "#{uri.scheme}://#{uri.host}:#{uri.port}"
      end

      Faraday.new(url: base_url) do |f|
        f.options.timeout = 10
        f.options.open_timeout = 5
        # Set Host header to original hostname when using resolved IP (HTTP only)
        f.headers["Host"] = uri.host if resolved_ip && uri.scheme == "http"
        f.adapter Faraday.default_adapter
      end
    end

    def parse(response)
      feed = Feedjira.parse(response.body)

      articles = feed.entries.map do |entry|
        ArticleData.new(
          title: sanitize(entry.title),
          url: entry.url || entry.entry_id,
          published_at: entry.published || entry.updated || Time.current,
          summary: sanitize(entry.summary || entry.content)
        )
      end

      description = begin
        feed.description
      rescue NoMethodError
        nil
      end

      Result.new(
        site_title: sanitize(feed.title),
        site_description: sanitize(description),
        articles: articles,
        etag: response.headers["etag"],
        last_modified: response.headers["last-modified"]
      )
    rescue Feedjira::NoParserAvailable => e
      raise ParseError, "Failed to parse feed: #{e.message}"
    rescue ParseError
      raise
    rescue StandardError => e
      raise ParseError, "Failed to parse feed: #{e.message}"
    end

    def sanitize(text)
      return nil if text.nil?

      ActionController::Base.helpers.strip_tags(text).strip
    end
  end
end
