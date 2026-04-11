class User < ApplicationRecord
  has_many :rss_sites, dependent: :destroy
  has_many :articles, dependent: :destroy
  has_many :categories, dependent: :destroy

  validates :provider, presence: true
  validates :uid, presence: true

  def self.find_or_create_from_auth(auth)
    find_or_create_by!(provider: auth["provider"], uid: auth["uid"])
  end
end
