FactoryBot.define do
  factory :rss_site do
    user
    sequence(:title) { |n| "RSS Site #{n}" }
    sequence(:url) { |n| "https://example.com/feed#{n}.xml" }
  end
end
