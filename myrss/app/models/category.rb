class Category < ApplicationRecord
  belongs_to :user
  has_many :categorizations, dependent: :destroy
  has_many :rss_sites, through: :categorizations

  validates :name, presence: true, uniqueness: { scope: :user_id }
end
