require "rails_helper"
require "rantly/rspec_extensions"

# Feature: rss-reader, Property 14: バックオフ機構によるフェッチ自動停止
# error_count が MAX_ERROR_COUNT を超えたサイトのフェッチがスキップされることを検証
# Validates: 設計方針（バックオフ機構）
RSpec.describe FeedSyncService, "Property 14: backoff mechanism auto-stop" do
  it "skips fetching sites with error_count exceeding MAX_ERROR_COUNT" do
    property_of {
      # Generate error_count above the threshold
      range(FeedSyncService::MAX_ERROR_COUNT + 1, FeedSyncService::MAX_ERROR_COUNT + 50)
    }.check(10) { |error_count|
      user = create(:user)
      set_rls_context(user)

      # Create a site with error_count above threshold
      errored_site = create(:rss_site, user: user, error_count: error_count)

      # FeedParser and UrlValidator should NOT be called for this site
      expect(UrlValidator).not_to receive(:validate!)
      expect(FeedParser).not_to receive(:call)

      # Stub broadcast to avoid partial template errors
      allow(Turbo::StreamsChannel).to receive(:broadcast_prepend_to)

      new_articles = FeedSyncService.sync_all(user)

      expect(new_articles).to be_empty

      # Verify the site's error_count was not modified
      errored_site.reload
      expect(errored_site.error_count).to eq(error_count)
    }
  end

  it "fetches sites with error_count at or below MAX_ERROR_COUNT" do
    property_of {
      range(0, FeedSyncService::MAX_ERROR_COUNT)
    }.check(10) { |error_count|
      user = create(:user)
      set_rls_context(user)

      site = create(:rss_site, user: user, error_count: error_count)

      # Expect UrlValidator and FeedParser to be called
      allow(UrlValidator).to receive(:validate!).and_return("93.184.216.34")
      allow(FeedParser).to receive(:call).and_return(nil)

      # Stub broadcast
      allow(Turbo::StreamsChannel).to receive(:broadcast_prepend_to)

      FeedSyncService.sync_all(user)

      expect(UrlValidator).to have_received(:validate!).with(site.url)
    }
  end
end
