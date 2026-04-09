class Article < ApplicationRecord
  include CursorPageable

  belongs_to :rss_site, optional: true
  belongs_to :user

  validates :title, presence: true
  validates :url, presence: true, uniqueness: { scope: :user_id }
  validates :published_at, presence: true

  scope :older_than, ->(days) { where("published_at < ?", days.days.ago) }
end
