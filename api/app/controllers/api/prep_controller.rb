module Api
  # GET /api/prep: the three-step assessment-prep overview. Step 1 is the coding
  # resources (practice happens off-site); steps 2 and 3 are the scored practice
  # runs, with their attempt history so progress across days is visible.
  class PrepController < BaseController
    HISTORY_LIMIT = 30

    def show
      attempts = PrepAttempt.recent_first.limit(HISTORY_LIMIT)

      render json: {
        prep: {
          coding: AssessmentPrep::Bank.coding,
          sections: PrepAttempt::KINDS.map do |kind|
            AssessmentPrep::Presenter::KIND_META.fetch(kind).merge("kind" => kind)
          end,
          attempts: attempts.map { |a| AssessmentPrep::Presenter.summary(a) }
        }
      }
    end
  end
end
