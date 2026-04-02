class RssSite < ApplicationRecord
  include CursorPageable
  self.cursor_timestamp_column = :created_at

  belongs_to :user
  has_many :articles, dependent: :nullify
  has_many :categorizations, dependent: :destroy
  has_many :categories, through: :categorizations

  validates :url, presence: true, uniqueness: { scope: :user_id }
  validates :title, presence: true
end
