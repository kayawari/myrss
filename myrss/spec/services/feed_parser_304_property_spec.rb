require "rails_helper"
require "rantly/rspec_extensions"

# Feature: rss-reader, Property 13: 条件付きリクエストによる304処理
# 304 Not Modified 時に記事追加なし・etag/last_modified 不変であることを検証
# Validates: 設計方針（外部サーバー負荷軽減）
RSpec.describe FeedParser, "Property 13: conditional request 304 handling" do
  it "returns nil when server responds with 304 Not Modified" do
    property_of {
      etag = "\"#{string(:alnum)}\"".strip
      etag = "\"abc123\"" if etag == "\"\""
      last_modified = (Time.current - range(1, 30).days).httpdate
      [etag, last_modified]
    }.check(10) { |etag, last_modified|
      response_304 = instance_double(Faraday::Response,
        status: 304,
        body: "",
        headers: {}
      )

      conn_double = instance_double(Faraday::Connection)
      allow(conn_double).to receive(:get) do |_path, &block|
        # Verify conditional headers are sent
        req = Struct.new(:headers).new({})
        block.call(req) if block
        expect(req.headers["If-None-Match"]).to eq(etag)
        expect(req.headers["If-Modified-Since"]).to eq(last_modified)
        response_304
      end
      allow(Faraday).to receive(:new).and_return(conn_double)

      result = FeedParser.call(
        "https://example.com/feed.xml",
        etag: etag,
        last_modified: last_modified
      )

      expect(result).to be_nil
    }
  end
end
