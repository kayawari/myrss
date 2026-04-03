require "rails_helper"
require "rantly/rspec_extensions"

# Define a test controller that inherits ApplicationController's require_login filter.
# This verifies that any controller inheriting from ApplicationController
# enforces authentication via the require_login before_action.
class ProtectedTestController < ApplicationController
  def index
    render plain: "OK"
  end
end

# Feature: rss-reader, Property 2: 未認証ユーザーのアクセス拒否
# 保護されたページのURLに未ログイン状態でアクセスした場合、
# ログインページにリダイレクトされることを検証
# Validates: Requirements 1.7
RSpec.describe "Property 2: unauthenticated user access rejection", type: :request do
  before(:all) do
    Rails.application.routes.draw do
      get "login", to: "sessions#new", as: :login
      get "auth/google_oauth2/callback", to: "sessions#create"
      get "auth/failure", to: "sessions#failure"
      delete "logout", to: "sessions#destroy", as: :logout
      get "protected_test", to: "protected_test#index"
      root "protected_test#index"
    end
  end

  after(:all) do
    Rails.application.reload_routes!
  end

  it "redirects unauthenticated requests to the login page" do
    property_of {
      range(1, 10)
    }.check(10) { |_|
      # Ensure no session exists (fresh request)
      reset!

      get "/protected_test"

      expect(response).to redirect_to("/login"),
        "Expected unauthenticated request to redirect to /login, got #{response.status}"
    }
  end

  it "does not redirect when user is authenticated" do
    user = create(:user)

    property_of {
      range(1, 10)
    }.check(10) { |_|
      # Simulate login via OmniAuth test mode
      OmniAuth.config.test_mode = true
      OmniAuth.config.mock_auth[:google_oauth2] = OmniAuth::AuthHash.new(
        provider: user.provider,
        uid: user.uid
      )
      # OmniAuth test mode intercepts GET to the callback path
      get "/auth/google_oauth2/callback"

      get "/protected_test"

      expect(response).to have_http_status(:ok),
        "Expected authenticated request to return 200, got #{response.status}"

      OmniAuth.config.test_mode = false
    }
  end
end
