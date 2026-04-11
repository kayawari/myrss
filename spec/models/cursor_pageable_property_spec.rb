require "rails_helper"
require "rantly/rspec_extensions"

# Feature: rss-reader, Property 7: カーソルベースページングの正確性
# ランダムなレコードセットに対して全ページを順次取得し、
# (a) 各ページ内の降順維持、(b) ページ間の重複なし、(c) 全レコードの完全性を検証
# Validates: Requirements 3.1, 3.6, 4.2, 6.3
RSpec.describe CursorPageable, "Property 7: cursor-based pagination correctness", type: :model do
  it "returns all records in descending order without duplicates across pages" do
    property_of {
      record_count = range(0, 50)
      page_size = range(1, 10)
      [record_count, page_size]
    }.check(10) { |record_count, page_size|
      # Clean up from previous iteration
      Article.delete_all
      User.delete_all

      user = create(:user)

      # Create articles with distinct published_at timestamps
      articles = record_count.times.map do |i|
        create(:article,
          user: user,
          published_at: Time.zone.now - i.hours,
          url: "https://example.com/prop7/#{SecureRandom.uuid}"
        )
      end

      # Collect all records via cursor pagination
      collected_ids = []
      cursor = nil

      loop do
        page = Article.cursor_paginate(cursor: cursor, limit: page_size)
        break if page.empty?

        page_records = page.to_a

        # (a) Each page maintains descending order
        page_records.each_cons(2) do |a, b|
          expect(a.published_at).to be >= b.published_at
          if a.published_at == b.published_at
            expect(a.id).to be > b.id
          end
        end

        collected_ids.concat(page_records.map(&:id))
        cursor = Article.encode_cursor(page_records.last)
      end

      # (b) No duplicates across pages
      expect(collected_ids.uniq.size).to eq(collected_ids.size)

      # (c) All records are present
      expected_ids = articles.map(&:id).sort
      expect(collected_ids.sort).to eq(expected_ids)
    }
  end
end
