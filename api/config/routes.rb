Rails.application.routes.draw do
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Application API. All client-facing endpoints live under /api.
  namespace :api do
    get "health", to: "health#show"
    resource :session, only: %i[create destroy]
    resource :intake, only: %i[show update], controller: "intake"

    # Single-user structured profile and resume ingest. The portfolio export
    # pipeline pushes its JSON Resume + PDF to POST /api/profile/resume.
    resource :profile, only: %i[show update], controller: "profile"
    post "profile/resume", to: "resume_documents#create"
    get "push/vapid_public_key", to: "push_subscriptions#public_key"
    resource :push_subscription, only: %i[create destroy]
    get "digest", to: "digest#show"
    get "ingestion_batches", to: "ingestion_batches#index"
    resources :job_posts, only: %i[index show create] do
      post :lookup, on: :collection
      post :score, on: :member
      patch :application_status, on: :member
      patch :lifecycle, on: :member
      patch :lifecycle, on: :collection, action: :bulk_lifecycle
      resource :cover_letter_draft, only: %i[show create]
      resources :contact_candidates, only: %i[index create]
    end
    resources :contact_candidates, only: [] do
      resources :outreach_drafts, only: %i[create]
    end
    resources :applications, only: %i[index show create] do
      patch :draft, on: :member
      patch :status, on: :member
      post :submit, on: :member
    end
    # Owner-only assessment prep (work simulation + work-style survey practice).
    get "prep", to: "prep#show"
    # Coding-practice checklist (Blind 75 + owner-added problems).
    get "prep/problems/report", to: "prep_problems#report"
    # Two-way sync with the owner's GitHub solutions repo. Declared before the
    # :slug resource below, which would otherwise swallow "sync" as a slug.
    post "prep/problems/sync", to: "prep_problems#sync"
    resources :prep_problems, path: "prep/problems", param: :slug, only: %i[index create update destroy],
                              constraints: { slug: /[a-z0-9]+(?:-[a-z0-9]+)*/ }, format: false do
      # Complexity + reasoning for the saved solution (AssessmentPrep::SolutionAnalyzer).
      post :analysis, on: :member
    end
    resources :prep_attempts, path: "prep/attempts", only: %i[create show update] do
      post :submit, on: :member
      post :grade, on: :member
      post :assistant, on: :member
      get :report, on: :member
    end
    resources :worker_tasks, only: %i[index] do
      post :report, on: :member
    end
  end

  post "webhooks/resend/inbound", to: "webhooks/resend#inbound"

  # Defines the root path route ("/")
  # root "posts#index"
end
