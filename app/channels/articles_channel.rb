# frozen_string_literal: true

class ArticlesChannel < ApplicationCable::Channel
  def subscribed
    stream_from "articles:user_#{current_user.id}"
  end
end
