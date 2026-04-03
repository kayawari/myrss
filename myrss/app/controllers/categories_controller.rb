class CategoriesController < ApplicationController
  # GET /categories
  def index
    @categories = current_user.categories
      .left_joins(:categorizations)
      .select("categories.*, COUNT(categorizations.id) AS rss_sites_count")
      .group("categories.id")
      .order(:name)
    @category = current_user.categories.build
  end

  # POST /categories
  def create
    @category = current_user.categories.build(params.expect(category: [:name]))

    if @category.save
      redirect_to categories_path, notice: "カテゴリを作成しました"
    else
      @categories = current_user.categories
        .left_joins(:categorizations)
        .select("categories.*, COUNT(categorizations.id) AS rss_sites_count")
        .group("categories.id")
        .order(:name)
      render :index, status: :unprocessable_entity
    end
  end

  # DELETE /categories/:id
  def destroy
    category = current_user.categories.find(params[:id])
    category.destroy!
    redirect_to categories_path, notice: "カテゴリを削除しました"
  rescue ActiveRecord::RecordNotFound
    redirect_to categories_path, alert: "カテゴリが見つかりません"
  rescue ActiveRecord::RecordNotDestroyed
    redirect_to categories_path, alert: "カテゴリの削除に失敗しました"
  end
end
