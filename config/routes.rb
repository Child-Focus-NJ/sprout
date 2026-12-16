Rails.application.routes.draw do
  get "system_management/index"
  get "welcome/index"
  get "application_dashboard", to: "application_dashboard#index", as: :application_dashboard
  post "application_dashboard/new_inquiries/:volunteer_id/dismiss", to: "application_dashboard#dismiss_new_inquiry",
                                                                    as: :dismiss_new_inquiry
  post "application_dashboard/new_inquiries/clear", to: "application_dashboard#clear_new_inquiries",
                                                    as: :clear_new_inquiries
  get "admin/settings", to: "admin/settings#index", as: :admin_settings
  patch "admin/settings", to: "admin/settings#update"
  get "application_dashboard", to: "application_dashboard#index"
  get "admin/settings", to: "admin/settings#index"

  namespace :admin do
    resource :data_export, only: [ :create ], controller: "data_exports"
    resource :usage_report, only: [ :show ], controller: "usage_reports"

    resources :communication_templates do
      member do
        get :preview
        post :preview
      end
    end
  end
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html
  resources :information_sessions do
    member do
      get :sign_in
      post :check_in
      delete "remove_attendee/:volunteer_id", to: "information_sessions#remove_attendee", as: "remove_attendee"
    end
  end
  resources :volunteers do
    collection do
      post :bulk_add_note
      post :bulk_send_sms
      post :bulk_send_email
      post :bulk_send_application
    end

    member do
      patch :update_status
      post :send_application
      patch :mark_submitted
      get :sms
      get :sms_template
      post :send_sms
      get :email
      get :email_template
      post :send_email
      post :add_note
      patch "notes/:note_id", to: "volunteers#update_note", as: "update_note"
      delete "notes/:note_id", to: "volunteers#destroy_note", as: "delete_note"
    end
  end
  resource :inquiry_form, controller: "inquiry_form"
  resources :reporting_exporting do
    collection do
      post :export_report
    end
  end

  resource :system_management, only: [ :show ], controller: "system_management" do
    collection do
      post :import
      post :export_data
    end
  end
  resources :reminder_frequencies, only: [ :create, :update, :destroy ]
  resources :volunteer_tags, only: [ :create, :update, :destroy ]
  resources :users, only: [ :create, :update ]
  resources :referral_sources, only: [ :create, :update, :destroy ]
  resources :note_categories, only: [ :create, :update, :destroy ]
  resources :duplicate_dismissals, only: [ :create ]
  resources :duplicate_merges, only: [ :create ]

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  # get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  # get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  get "/auth/:provider/callback", to: "sessions#create"
  get "/auth/failure", to: "sessions#failure"
  get "/login", to: "sessions#new", as: :login
  delete "/logout", to: "sessions#destroy", as: :logout

  get "/favicon.ico", to: proc { [ 204, {}, [] ] }


  # Defines the root path route ("/")
  root "welcome#index"
end
