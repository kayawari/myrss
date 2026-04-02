require "rails_helper"

RSpec.describe Category, type: :model do
  describe "validations" do
    let(:user) { create(:user) }

    it "is valid with name and user" do
      category = build(:category, user: user)
      expect(category).to be_valid
    end

    it "is invalid without name" do
      category = build(:category, user: user, name: nil)
      expect(category).not_to be_valid
    end

    it "is invalid with duplicate name for same user" do
      create(:category, user: user, name: "Tech")
      category = build(:category, user: user, name: "Tech")
      expect(category).not_to be_valid
    end

    it "allows same name for different users" do
      other_user = create(:user)
      create(:category, user: user, name: "Tech")
      category = build(:category, user: other_user, name: "Tech")
      expect(category).to be_valid
    end
  end

  describe "associations" do
    it "destroys categorizations on destroy but keeps rss_sites" do
      user = create(:user)
      category = create(:category, user: user)
      site = create(:rss_site, user: user)
      create(:categorization, rss_site: site, category: category)

      expect { category.destroy }.to change(Categorization, :count).by(-1)
      expect(RssSite.exists?(site.id)).to be true
    end
  end
end
