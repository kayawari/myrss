require "rails_helper"

RSpec.describe Article, type: :model do
  describe "validations" do
    let(:user) { create(:user) }

    it "is valid with all required attributes" do
      article = build(:article, user: user)
      expect(article).to be_valid
    end

    it "is invalid without title" do
      article = build(:article, user: user, title: nil)
      expect(article).not_to be_valid
    end

    it "is invalid without url" do
      article = build(:article, user: user, url: nil)
      expect(article).not_to be_valid
    end

    it "is invalid without published_at" do
      article = build(:article, user: user, published_at: nil)
      expect(article).not_to be_valid
    end

    it "is invalid with duplicate url for same user" do
      create(:article, user: user, url: "https://example.com/article/1")
      article = build(:article, user: user, url: "https://example.com/article/1")
      expect(article).not_to be_valid
    end

    it "allows optional rss_site" do
      article = build(:article, user: user, rss_site: nil)
      expect(article).to be_valid
    end
  end
end
