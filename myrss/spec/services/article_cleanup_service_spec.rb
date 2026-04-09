require "rails_helper"

RSpec.describe ArticleCleanupService do
  describe ".cleanup" do
    let(:user) { create(:user) }

    before { set_rls_context(user) }

    it "deletes articles older than RETENTION_DAYS" do
      old_article = create(:article, user: user, published_at: (ArticleCleanupService::RETENTION_DAYS + 1).days.ago)

      ArticleCleanupService.cleanup(user)

      expect(Article.exists?(old_article.id)).to be false
    end

    it "does not delete articles within RETENTION_DAYS" do
      recent_article = create(:article, user: user, published_at: (ArticleCleanupService::RETENTION_DAYS - 1).days.ago)

      ArticleCleanupService.cleanup(user)

      expect(Article.exists?(recent_article.id)).to be true
    end

    it "sets RLS context to the given user before deleting" do
      allow(ApplicationRecord.connection).to receive(:exec_query).and_call_original

      ArticleCleanupService.cleanup(user)

      expect(ApplicationRecord.connection).to have_received(:exec_query)
        .with(anything, "RLS", [ user.id.to_s ])
    end

    it "returns the number of deleted articles" do
      create_list(:article, 3, user: user, published_at: (ArticleCleanupService::RETENTION_DAYS + 1).days.ago)
      create(:article, user: user, published_at: 1.day.ago)

      result = ArticleCleanupService.cleanup(user)

      expect(result).to eq(3)
    end

    it "returns 0 when there are no old articles" do
      create(:article, user: user, published_at: 1.day.ago)

      result = ArticleCleanupService.cleanup(user)

      expect(result).to eq(0)
    end
  end
end
