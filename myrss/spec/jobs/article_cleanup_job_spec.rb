require "rails_helper"

RSpec.describe ArticleCleanupJob do
  describe "#perform" do
    it "calls ArticleCleanupService.cleanup with the user" do
      user = create(:user)
      allow(ArticleCleanupService).to receive(:cleanup)

      described_class.new.perform(user.id)

      expect(ArticleCleanupService).to have_received(:cleanup).with(user)
    end

    it "does nothing when the user does not exist" do
      allow(ArticleCleanupService).to receive(:cleanup)

      described_class.new.perform(-1)

      expect(ArticleCleanupService).not_to have_received(:cleanup)
    end
  end
end
