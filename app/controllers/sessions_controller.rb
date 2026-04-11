class SessionsController < ApplicationController
  skip_before_action :require_login, only: [ :new, :create, :failure ]

  # GET /login
  def new
  end

  # GET /auth/google_oauth2/callback
  def create
    auth = request.env["omniauth.auth"]
    user = User.find_or_create_from_auth(auth)

    reset_session
    session[:user_id] = user.id

    redirect_to root_path, notice: "ログインしました"
  end

  # DELETE /logout
  def destroy
    reset_session
    redirect_to login_path, notice: "ログアウトしました"
  end

  # GET /auth/failure
  def failure
    redirect_to login_path, alert: "認証に失敗しました: #{params[:message]}"
  end
end
