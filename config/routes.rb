Rails.application.routes.draw do
  # Health check
  get "up" => "rails/health#show", as: :rails_health_check

  # Authentication
  get "login", to: "sessions#new", as: :login
  get "auth/google_oauth2/callback", to: "sessions#create"
  get "auth/failure", to: "sessions#failure"
  delete "logout", to: "sessions#destroy", as: :logout

  # Resources
  resources :articles, only: [ :index ]
  resources :rss_sites, only: [ :index, :new, :create, :destroy ]
  resources :categories, only: [ :index, :create, :destroy ]

  root "articles#index"
end
