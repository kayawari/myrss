# Helper to set RLS context for tests.
# Supabase tables have RLS enabled, so we need to set app.current_user_id
# for queries to return results.
module RlsHelper
  def set_rls_context(user)
    ApplicationRecord.connection.exec_query(
      "SELECT set_config('app.current_user_id', $1, true)",
      "RLS",
      [user.id.to_s]
    )
  end
end

RSpec.configure do |config|
  config.include RlsHelper

  # Automatically set RLS context before each example that has :rls metadata
  config.before(:each) do
    # By default, bypass RLS by using superuser (no set_config needed for writes
    # since the postgres user is a superuser and bypasses RLS).
    # Tests that need RLS enforcement should explicitly call set_rls_context.
  end
end
