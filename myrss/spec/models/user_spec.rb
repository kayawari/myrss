require "rails_helper"

RSpec.describe User, type: :model do
  describe "validations" do
    it "is valid with provider and uid" do
      user = build(:user)
      expect(user).to be_valid
    end

    it "is invalid without provider" do
      user = build(:user, provider: nil)
      expect(user).not_to be_valid
    end

    it "is invalid without uid" do
      user = build(:user, uid: nil)
      expect(user).not_to be_valid
    end
  end

  describe "associations" do
    it { is_expected.to respond_to(:rss_sites) }
    it { is_expected.to respond_to(:articles) }
    it { is_expected.to respond_to(:categories) }
  end

  describe ".find_or_create_from_auth" do
    let(:auth) { { "provider" => "google_oauth2", "uid" => "12345" } }

    it "creates a new user when none exists" do
      expect {
        User.find_or_create_from_auth(auth)
      }.to change(User, :count).by(1)
    end

    it "returns existing user on subsequent calls" do
      user1 = User.find_or_create_from_auth(auth)
      user2 = User.find_or_create_from_auth(auth)
      expect(user1.id).to eq(user2.id)
    end
  end
end
