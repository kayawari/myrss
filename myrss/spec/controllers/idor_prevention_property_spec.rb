require "rails_helper"
require "rantly/rspec_extensions"

# Feature: rss-reader, Property 8: リソースの認可チェック（IDOR防止 + RLS）
# 任意のユーザーAとユーザーBに対して、ユーザーAがユーザーBのRSSサイト・カテゴリ・記事に
# アクセスまたは操作を試みた場合、(a) Rails側の current_user スコープでアクセスが拒否され、
# (b) RLSポリシーによりDBレベルでもデータが返されないこと。
# Validates: 設計方針（IDOR防止 + RLS）
RSpec.describe "Property 8: リソースの認可チェック（IDOR防止 + RLS）", type: :request do
  let!(:user_a) { create(:user) }
  let!(:user_b) { create(:user) }

  # User B's resources (the ones User A should NOT be able to access)
  let!(:user_b_category) { create(:category, user: user_b) }
  let!(:user_b_rss_site) { create(:rss_site, user: user_b) }
  let!(:user_b_article) do
    create(:article, user: user_b, rss_site: user_b_rss_site)
  end
  let!(:user_b_categorization) do
    create(:categorization, rss_site: user_b_rss_site, category: user_b_category)
  end

  # User A's resources (for comparison)
  let!(:user_a_category) { create(:category, user: user_a) }
  let!(:user_a_rss_site) { create(:rss_site, user: user_a) }
  let!(:user_a_article) do
    create(:article, user: user_a, rss_site: user_a_rss_site)
  end

  # Helper: simulate login as a given user
  def login_as(user)
    OmniAuth.config.test_mode = true
    OmniAuth.config.mock_auth[:google_oauth2] = OmniAuth::AuthHash.new(
      provider: user.provider,
      uid: user.uid
    )
    get "/auth/google_oauth2/callback"
  end

  # Helper: set RLS context and switch to authenticated role
  # The postgres role has BYPASSRLS, so we must switch to the
  # 'authenticated' role (which does not bypass RLS) to test RLS enforcement.
  def set_rls_context_with_role(user)
    conn = ApplicationRecord.connection
    conn.execute("SET LOCAL ROLE authenticated")
    conn.exec_query(
      "SELECT set_config('app.current_user_id', $1, true)",
      "RLS",
      [user.id.to_s]
    )
  end

  # Helper: reset role back to postgres (needed for cleanup within transaction)
  def reset_role
    ApplicationRecord.connection.execute("RESET ROLE")
  end

  describe "(a) Rails current_user スコープによるIDOR防止" do
    before { login_as(user_a) }

    it "User A cannot see User B's rss_sites via index" do
      property_of {
        range(1, 10)
      }.check(10) { |_|
        get "/rss_sites"
        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include(user_b_rss_site.title)
        expect(response.body).to include(user_a_rss_site.title)
      }
    end

    it "User A cannot delete User B's rss_site" do
      property_of {
        range(1, 10)
      }.check(10) { |_|
        expect {
          delete "/rss_sites/#{user_b_rss_site.id}"
        }.not_to change { RssSite.count }
        expect(response).to redirect_to(rss_sites_path)
      }
    end

    it "User A cannot see User B's articles via index" do
      property_of {
        range(1, 10)
      }.check(10) { |_|
        get "/articles"
        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include(user_b_article.title)
        expect(response.body).to include(user_a_article.title)
      }
    end

    it "User A cannot see User B's categories via index" do
      property_of {
        range(1, 10)
      }.check(10) { |_|
        get "/categories"
        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include(user_b_category.name)
        expect(response.body).to include(user_a_category.name)
      }
    end

    it "User A cannot delete User B's category" do
      property_of {
        range(1, 10)
      }.check(10) { |_|
        expect {
          delete "/categories/#{user_b_category.id}"
        }.not_to change { Category.count }
        expect(response).to redirect_to(categories_path)
      }
    end
  end

  describe "(b) RLSポリシーによるDBレベルのデータ分離" do
    after(:each) { reset_role }

    it "RLS prevents User A from querying User B's rss_sites" do
      property_of {
        range(1, 10)
      }.check(10) { |_|
        set_rls_context_with_role(user_a)

        sites = RssSite.all.to_a
        site_ids = sites.map(&:id)

        expect(site_ids).to include(user_a_rss_site.id)
        expect(site_ids).not_to include(user_b_rss_site.id)

        reset_role
      }
    end

    it "RLS prevents User A from querying User B's articles" do
      property_of {
        range(1, 10)
      }.check(10) { |_|
        set_rls_context_with_role(user_a)

        articles = Article.all.to_a
        article_ids = articles.map(&:id)

        expect(article_ids).to include(user_a_article.id)
        expect(article_ids).not_to include(user_b_article.id)

        reset_role
      }
    end

    it "RLS prevents User A from querying User B's categories" do
      property_of {
        range(1, 10)
      }.check(10) { |_|
        set_rls_context_with_role(user_a)

        categories = Category.all.to_a
        category_ids = categories.map(&:id)

        expect(category_ids).to include(user_a_category.id)
        expect(category_ids).not_to include(user_b_category.id)

        reset_role
      }
    end

    it "RLS prevents User A from querying User B's categorizations" do
      property_of {
        range(1, 10)
      }.check(10) { |_|
        set_rls_context_with_role(user_a)

        categorizations = Categorization.all.to_a
        categorization_rss_site_ids = categorizations.map(&:rss_site_id)

        expect(categorization_rss_site_ids).not_to include(user_b_rss_site.id)

        reset_role
      }
    end

    it "RLS prevents User A from finding User B's rss_site by ID" do
      property_of {
        range(1, 10)
      }.check(10) { |_|
        set_rls_context_with_role(user_a)

        expect {
          RssSite.find(user_b_rss_site.id)
        }.to raise_error(ActiveRecord::RecordNotFound)

        reset_role
      }
    end

    it "RLS prevents User A from finding User B's article by ID" do
      property_of {
        range(1, 10)
      }.check(10) { |_|
        set_rls_context_with_role(user_a)

        expect {
          Article.find(user_b_article.id)
        }.to raise_error(ActiveRecord::RecordNotFound)

        reset_role
      }
    end

    it "RLS prevents User A from finding User B's category by ID" do
      property_of {
        range(1, 10)
      }.check(10) { |_|
        set_rls_context_with_role(user_a)

        expect {
          Category.find(user_b_category.id)
        }.to raise_error(ActiveRecord::RecordNotFound)

        reset_role
      }
    end
  end
end
