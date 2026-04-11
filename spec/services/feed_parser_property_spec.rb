require "rails_helper"
require "rantly/rspec_extensions"

# Feature: rss-reader, Property 11: フィードパースの正確性
# 有効な RSS 2.0 / Atom フィードXMLに対して、パース結果の各記事が必須フィールドを持つことを検証
# Validates: Requirements 6.1, 6.2
RSpec.describe FeedParser, "Property 11: feed parse accuracy" do
  def random_rss_xml(item_count)
    items = item_count.times.map { |i|
      title = "Article #{i} #{SecureRandom.hex(4)}"
      link = "https://example.com/article/#{SecureRandom.hex(8)}"
      pub_date = (Time.current - rand(30).days).rfc2822
      desc = "Summary for article #{i}"
      <<~ITEM
        <item>
          <title>#{title}</title>
          <link>#{link}</link>
          <pubDate>#{pub_date}</pubDate>
          <description>#{desc}</description>
        </item>
      ITEM
    }.join

    <<~XML
      <?xml version="1.0" encoding="UTF-8"?>
      <rss version="2.0">
        <channel>
          <title>Test Feed #{SecureRandom.hex(4)}</title>
          <description>A test RSS feed</description>
          <link>https://example.com</link>
          #{items}
        </channel>
      </rss>
    XML
  end

  def random_atom_xml(entry_count)
    entries = entry_count.times.map { |i|
      title = "Entry #{i} #{SecureRandom.hex(4)}"
      link = "https://example.com/entry/#{SecureRandom.hex(8)}"
      updated = (Time.current - rand(30).days).iso8601
      summary = "Summary for entry #{i}"
      <<~ENTRY
        <entry>
          <title>#{title}</title>
          <link href="#{link}"/>
          <id>#{link}</id>
          <updated>#{updated}</updated>
          <summary>#{summary}</summary>
        </entry>
      ENTRY
    }.join

    <<~XML
      <?xml version="1.0" encoding="UTF-8"?>
      <feed xmlns="http://www.w3.org/2005/Atom">
        <title>Test Atom Feed #{SecureRandom.hex(4)}</title>
        <link href="https://example.com"/>
        <id>https://example.com/feed</id>
        <updated>#{Time.current.iso8601}</updated>
        #{entries}
      </feed>
    XML
  end

  def stub_fetch(xml, etag: nil, last_modified: nil)
    response = instance_double(Faraday::Response,
      status: 200,
      body: xml,
      headers: { "etag" => etag, "last-modified" => last_modified }
    )
    allow(Faraday).to receive(:new).and_return(
      instance_double(Faraday::Connection).tap do |conn|
        allow(conn).to receive(:get).and_return(response)
      end
    )
  end

  it "parses RSS 2.0 feeds with all required fields present" do
    property_of {
      range(1, 10)
    }.check(10) { |item_count|
      xml = random_rss_xml(item_count)
      stub_fetch(xml)

      result = FeedParser.call("https://example.com/feed.xml")

      expect(result).to be_a(FeedParser::Result)
      expect(result.site_title).to be_present
      expect(result.articles.size).to eq(item_count)

      result.articles.each do |article|
        expect(article).to be_a(FeedParser::ArticleData)
        expect(article.title).to be_present
        expect(article.url).to be_present
        expect(article.published_at).to be_present
      end
    }
  end

  it "parses Atom feeds with all required fields present" do
    property_of {
      range(1, 10)
    }.check(10) { |entry_count|
      xml = random_atom_xml(entry_count)
      stub_fetch(xml)

      result = FeedParser.call("https://example.com/feed.xml")

      expect(result).to be_a(FeedParser::Result)
      expect(result.site_title).to be_present
      expect(result.articles.size).to eq(entry_count)

      result.articles.each do |article|
        expect(article).to be_a(FeedParser::ArticleData)
        expect(article.title).to be_present
        expect(article.url).to be_present
        expect(article.published_at).to be_present
      end
    }
  end

  it "sanitizes HTML tags from title and summary" do
    xml = <<~XML
      <?xml version="1.0" encoding="UTF-8"?>
      <rss version="2.0">
        <channel>
          <title><b>Bold</b> Feed</title>
          <description>Desc</description>
          <link>https://example.com</link>
          <item>
            <title>&lt;script&gt;alert('xss')&lt;/script&gt;Title</title>
            <link>https://example.com/1</link>
            <pubDate>#{Time.current.rfc2822}</pubDate>
            <description>&lt;img src=x onerror=alert(1)&gt;Summary</description>
          </item>
        </channel>
      </rss>
    XML
    stub_fetch(xml)

    result = FeedParser.call("https://example.com/feed.xml")

    expect(result.site_title).not_to include("<b>")
    result.articles.each do |article|
      expect(article.title).not_to match(/<[^>]+>/)
      expect(article.summary.to_s).not_to match(/<[^>]+>/)
    end
  end
end
