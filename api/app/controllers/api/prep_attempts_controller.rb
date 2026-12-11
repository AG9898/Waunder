module Api
  # Practice attempts for the work simulation, the work-style surveys and the
  # AI-assisted repository task.
  #
  #   POST  /api/prep/attempts             {attempt: {kind}}       start (items without keys)
  #   GET   /api/prep/attempts/:id                                 resume, or the review once completed
  #   PATCH /api/prep/attempts/:id         {attempt: {responses}}  autosave answers so far
  #   POST  /api/prep/attempts/:id/submit  {attempt: {responses}}  score and freeze the review
  #   GET   /api/prep/attempts/:id/report                          the review as Markdown, for an agent
  #
  # A repository task (kind repo_task, with `scenario` and `assistant_mode`) differs:
  # its responses are `{files, test_runs}`; `assistant` sends one message to the IDE
  # assistant; `submit` freezes the files and moves to `grading`, releasing the hidden
  # tests to the browser's Pyodide runner; and `grade` takes that run's outcomes,
  # scores them and queues the written review (ReviewRepoTaskJob).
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
      return create_repo_task if kind == "repo_task"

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
      return render_grading if attempt.grading?

      attempt.update!(responses: attempt.kind == "repo_task" ? repo_task_responses : normalized_responses)
      render json: { attempt: AssessmentPrep::Presenter.summary(attempt) }
    end

    def submit
      return render_completed if attempt.completed?
      return render_grading if attempt.grading?
      return submit_repo_task if attempt.kind == "repo_task"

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

    # POST /api/prep/attempts/:id/assistant {message, open_file, files}
    # One assistant turn. The working copy the client sends is saved first; in
    # edit mode the assistant's file rewrites are applied to it. Both turns are
    # appended to the stored transcript. Not idempotent, and never retried.
    def assistant
      return render_error("not_repo_task", "Only repository tasks have an assistant", :unprocessable_content) unless attempt.kind == "repo_task"
      return render_completed if attempt.completed?
      return render_grading if attempt.grading?

      message = params[:message].to_s.strip
      return render_error("empty_message", "Type a message for the assistant", :unprocessable_content) if message.empty?

      task = AssessmentPrep::Bank.repo_task(attempt.layout.first["scenario"])
      files = AssessmentPrep::RepoTask::Files.normalize(params[:files]) || AssessmentPrep::RepoTask::Files.current(attempt, task)
      open_file = params[:open_file].to_s
      result = AssessmentPrep::RepoTask::Assistant.new(attempt: attempt, files: files, open_file: open_file, message: message.first(8000)).call

      files = files.merge(result.edits.to_h { |e| [ e["path"], e["content"] ] })
      now = Time.current.iso8601
      attempt.with_lock do
        attempt.update!(
          responses: attempt.responses.merge("files" => files),
          transcript: attempt.transcript + [
            { "role" => "user", "text" => message.first(8000), "open_file" => open_file, "at" => now },
            { "role" => "assistant", "text" => result.reply, "edits" => result.edits.map { |e| e["path"] }, "model" => result.model, "at" => Time.current.iso8601 }
          ]
        )
      end

      render json: { reply: result.reply, edits: result.edits, files: files }
    rescue AssessmentPrep::RepoTask::Assistant::LimitReached => e
      render_error("limit_reached", e.message, :too_many_requests)
    rescue OpenrouterClient::MissingApiKeyError
      render_error("llm_unavailable", "No OpenRouter key is configured, so the assistant is off", :service_unavailable)
    rescue OpenrouterClient::Error
      render_error("assistant_failed", "The assistant call failed. Try again.", :bad_gateway)
    end

    # POST /api/prep/attempts/:id/grade {results: {visible: [...], hidden: [...]}}
    def grade
      return render_completed if attempt.completed?
      return render_error("not_grading", "Submit the attempt first", :conflict) unless attempt.grading?

      results = params.dig(:attempt, :results)
      results = results.respond_to?(:to_unsafe_h) ? results.to_unsafe_h : {}
      attempt.with_lock do
        task = AssessmentPrep::Bank.repo_task(attempt.layout.first["scenario"])
        result = AssessmentPrep::RepoTask::Scorer.new(attempt, task: task, results: results, submitted_at: attempt.completed_at).call
        attempt.update!(status: "completed", result: result, score: result["score"])
      end
      ReviewRepoTaskJob.perform_later(attempt.id)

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

    def create_repo_task
      slug = params.dig(:attempt, :scenario).to_s
      mode = params.dig(:attempt, :assistant_mode).to_s
      task = AssessmentPrep::Bank.repo_task(slug)
      return render_error("invalid_scenario", "Unknown scenario", :unprocessable_content) if task.nil?
      return render_error("invalid_mode", "assistant_mode must be one of #{AssessmentPrep::RepoTask::Assistant::MODES.join(', ')}", :unprocessable_content) unless AssessmentPrep::RepoTask::Assistant::MODES.include?(mode)

      attempt = PrepAttempt.create!(
        kind: "repo_task",
        seed: Random.new_seed % (2**62),
        layout: [ { "scenario" => slug, "assistant_mode" => mode } ],
        responses: { "files" => task.fetch("starter"), "test_runs" => 0 },
        time_limit_seconds: task.fetch("time_limit_seconds", 3600),
        started_at: Time.current
      )
      render json: { attempt: AssessmentPrep::Presenter.detail(attempt) }, status: :created
    end

    # Freezes the files and releases the hidden tests; `grade` finishes the attempt.
    def submit_repo_task
      now = Time.current
      attempt.with_lock do
        attempt.update!(
          responses: repo_task_responses,
          status: "grading",
          completed_at: now,
          duration_seconds: (now - attempt.started_at).round
        )
      end
      render json: { attempt: AssessmentPrep::Presenter.detail(attempt) }
    end

    def repo_task_responses
      raw = params.dig(:attempt, :responses)
      files = AssessmentPrep::RepoTask::Files.normalize(raw.is_a?(ActionController::Parameters) ? raw[:files] : nil)
      runs = raw.is_a?(ActionController::Parameters) ? raw[:test_runs].to_i : 0
      attempt.responses.merge(
        "files" => files.presence || attempt.responses["files"],
        "test_runs" => [ runs, attempt.responses["test_runs"].to_i ].max
      )
    end

    def render_grading
      render_error("grading", "This attempt is frozen for grading", :conflict)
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
