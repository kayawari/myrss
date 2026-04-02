FactoryBot.define do
  factory :article do
    user
    rss_site { nil }
    sequence(:title) { |n| "Article #{n}" }
    sequence(:url) { |n| "https://example.com/article/#{n}" }
    published_at { Time.current }
    summary { "Article summary" }
  end
end
