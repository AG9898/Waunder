module Api
  # Practice attempts for the work simulation and work-style surveys.
  #
  #   POST  /api/prep/attempts             {attempt: {kind}}       start (items without keys)
  #   GET   /api/prep/attempts/:id                                 resume, or the review once completed
  #   PATCH /api/prep/attempts/:id         {attempt: {responses}}  autosave answers so far
  #   POST  /api/prep/attempts/:id/submit  {attempt: {responses}}  score and freeze the review
  #   GET   /api/prep/attempts/:id/report                          the review as Markdown, for an agent
  #
  # Answers are normalized against the attempt's own layout (AssessmentPrep::Responses),
  # so nothing the client sends can add items or reach the keys. A completed attempt is
  # immutable: saving or submitting it again is a 409, so a replayed submit can't
  # rewrite a stored result.
  class PrepAttemptsController < BaseController
    rescue_from ActiveRecord::RecordNotFound, with: :render_not_found

    def create
      kind = params.dig(:attempt, :kind).to_s
      return render_error("invalid_kind", "kind must be one of #{PrepAttempt::KINDS.join(', ')}", :unprocessable_content) unless PrepAttempt::KINDS.include?(kind)

      seed = Random.new_seed % (2**62)
      previous = PrepAttempt.where(kind: kind).recent_first.first
      layout = AssessmentPrep::Sampler.new(kind: kind, seed: seed, avoid_ids: previous&.layout.to_a.map { |e| e["item_id"] }).layout
      attempt = PrepAttempt.create!(
        kind: kind,
        seed: seed,
        layout: layout,
        time_limit_seconds: kind == "work_simulation" ? AssessmentPrep::Bank.simulation.fetch("time_limit_seconds") : nil,
        started_at: Time.current
      )

      render json: { attempt: AssessmentPrep::Presenter.detail(attempt) }, status: :created
    end

    def show
      render json: { attempt: AssessmentPrep::Presenter.detail(attempt) }
    end

    def update
      return render_completed if attempt.completed?

      attempt.update!(responses: normalized_responses)
      render json: { attempt: AssessmentPrep::Presenter.summary(attempt) }
    end

    def submit
      return render_completed if attempt.completed?

      now = Time.current
      attempt.with_lock do
        attempt.responses = normalized_responses if params.dig(:attempt, :responses).present?
        result = scorer.new(attempt, **scorer_options(now)).call
        attempt.update!(
          status: "completed",
          result: result,
          score: result["score"],
          completed_at: now,
          duration_seconds: (now - attempt.started_at).round
        )
      end

      render json: { attempt: AssessmentPrep::Presenter.detail(attempt) }
    end

    def report
      return render_error("not_completed", "Submit the attempt first", :conflict) unless attempt.completed?

      render json: { report: AssessmentPrep::Report.new(attempt).to_markdown }
    end

    private

    def attempt
      @attempt ||= PrepAttempt.find(params[:id])
    end

    def normalized_responses
      AssessmentPrep::Responses.normalize(attempt.kind, attempt.layout, params.dig(:attempt, :responses))
    end

    def scorer
      attempt.kind == "work_simulation" ? AssessmentPrep::SimulationScorer : AssessmentPrep::StyleScorer
    end

    def scorer_options(now)
      attempt.kind == "work_simulation" ? { submitted_at: now } : {}
    end

    def render_completed
      render_error("already_completed", "This attempt has already been submitted", :conflict)
    end

    def render_not_found
      render_error("not_found", "Attempt not found", :not_found)
    end

    def render_error(code, message, status)
      render json: { error: { code: code, message: message } }, status: status
    end
  end
end
