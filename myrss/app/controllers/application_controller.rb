class ApplicationController < ActionController::Base
  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  protect_from_forgery with: :exception
  before_action :require_login
  around_action :set_rls_context

  private

  def require_login
    redirect_to login_path unless current_user
  end

  def current_user
    @current_user ||= User.find_by(id: session[:user_id])
  end
  helper_method :current_user

  # Set Supabase RLS context per request using SET LOCAL
  # so PostgreSQL RLS policies can identify the current user
  def set_rls_context(&block)
    if current_user
      ApplicationRecord.connection.exec_query(
        "SELECT set_config('app.current_user_id', $1, true)",
        "RLS",
        [ current_user.id.to_s ]
      )
    end
    yield
  end
end
