require "rails_helper"

RSpec.describe Categorization, type: :model do
  describe "associations" do
    it { is_expected.to respond_to(:rss_site) }
    it { is_expected.to respond_to(:category) }
  end
end
