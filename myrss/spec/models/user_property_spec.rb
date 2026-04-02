require "rails_helper"
require "rantly/rspec_extensions"

# Feature: rss-reader, Property 1: Google認証によるユーザー作成の冪等性
# 同一の (provider, uid) で find_or_create_from_auth を複数回呼び出し、
# ユーザーレコード数が常に1であることを検証
# Validates: Requirements 1.3, 1.4
RSpec.describe User, "Property 1: idempotent user creation from auth", type: :model do
  it "creates exactly one user regardless of how many times find_or_create_from_auth is called" do
    property_of {
      uid = string(:alnum).strip
      uid = "uid_default" if uid.empty?
      call_count = range(2, 10)
      [uid, call_count]
    }.check(10) { |uid, call_count|
      auth = { "provider" => "google_oauth2", "uid" => uid }

      call_count.times { User.find_or_create_from_auth(auth) }

      matching = User.where(provider: "google_oauth2", uid: uid)
      expect(matching.count).to eq(1)
    }
  end
end
