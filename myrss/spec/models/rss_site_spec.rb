require "rails_helper"

RSpec.describe RssSite, type: :model do
  describe "validations" do
    let(:user) { create(:user) }

    it "is valid with all required attributes" do
      site = build(:rss_site, user: user)
      expect(site).to be_valid
    end

    it "is invalid without url" do
      site = build(:rss_site, user: user, url: nil)
      expect(site).not_to be_valid
    end

    it "is invalid without title" do
      site = build(:rss_site, user: user, title: nil)
      expect(site).not_to be_valid
    end

    it "is invalid with duplicate url for same user" do
      create(:rss_site, user: user, url: "https://example.com/feed.xml")
      site = build(:rss_site, user: user, url: "https://example.com/feed.xml")
      expect(site).not_to be_valid
    end

    it "allows same url for different users" do
      other_user = create(:user)
      create(:rss_site, user: user, url: "https://example.com/feed.xml")
      site = build(:rss_site, user: other_user, url: "https://example.com/feed.xml")
      expect(site).to be_valid
    end
  end

  describe "associations" do
    it "nullifies articles on destroy" do
      user = create(:user)
      site = create(:rss_site, user: user)
      article = create(:article, user: user, rss_site: site, rss_site_name: site.title)

      site.destroy

      article.reload
      expect(article.rss_site_id).to be_nil
    end

    it "destroys categorizations on destroy" do
      user = create(:user)
      site = create(:rss_site, user: user)
      category = create(:category, user: user)
      create(:categorization, rss_site: site, category: category)

      expect { site.destroy }.to change(Categorization, :count).by(-1)
    end
  end
end
