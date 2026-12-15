module Api
  # The coding-practice checklist: the Blind 75 (config) plus problems the
  # owner added by hand, each with a status, Markdown notes and a Python
  # solution (PrepProblemNote).
  #
  #   GET    /api/prep/problems                {categories, custom, summary}
  #   GET    /api/prep/problems/report         {report: Markdown of every touched problem}
  #   POST   /api/prep/problems/sync           {sync: {direction: "push"|"pull", slug?}}  GitHub
  #   POST   /api/prep/problems/:slug/analysis {problem: {analysis}}  complexity + reasoning
  #   POST   /api/prep/problems                {problem: {title, url?, difficulty?, category?, status?, notes?, solution?}}  add a custom problem
  #   PATCH  /api/prep/problems/:slug          {problem: {status?, notes?, solution?, (custom only) title?, url?, difficulty?, category?}}
  #   DELETE /api/prep/problems/:slug          custom problems only
  #
  # PATCH on an untouched Blind 75 slug creates its row. Writes are plain
  # upserts of the fields sent, so a replay leaves the same state.
  class PrepProblemsController < BaseController
    def index
      render json: AssessmentPrep::Problems.payload
    end

    def report
      render json: { report: AssessmentPrep::Problems.to_markdown }
    end

    # Two-way sync with the owner's GitHub solutions repository (NeetcodeSync).
    # "push" writes solutions written here to waunder/<category>/<slug>.py, and is
    # idempotent: a file whose bytes are already there makes no commit. "pull" imports
    # NeetCode's own submissions, and only into problems with no solution here yet.
    def sync
      raw = params[:sync].is_a?(ActionController::Parameters) ? params[:sync] : ActionController::Parameters.new
      direction = raw[:direction].to_s.presence || "push"
      return render_error("invalid_direction", "direction must be push or pull", :unprocessable_content) unless %w[push pull].include?(direction)

      client = GithubContentsClient.new
      outcomes = direction == "push" ? NeetcodeSync.push!(slug: raw[:slug].presence, client: client) : NeetcodeSync.pull!(client: client)

      render json: NeetcodeSync.summarize(outcomes).merge("direction" => direction, "repo" => client.repo)
    rescue GithubContentsClient::MissingTokenError
      render_error("github_not_configured", "Set GITHUB_TOKEN on the api service to push solutions to GitHub", :service_unavailable)
    rescue GithubContentsClient::Error => e
      render_error("github_failed", e.message, :bad_gateway)
    end

    # Complexity, reasoning and any concerns for the saved solution. The result is cached on
    # the row, so re-reading the problem costs nothing; pressing the button again re-analyses.
    # Correctness is NOT decided here — that comes from the owner's own checks, which run.
    def analysis
      row = find_row
      return render_not_found if row.nil?

      result = AssessmentPrep::SolutionAnalyzer.call(row)
      return render json: { problem: AssessmentPrep::Problems.present(row.reload) } if result.analyzed?
      return render_error("analysis_unavailable", skip_message(result.detail), :service_unavailable) if result.skipped?

      render_error("analysis_failed", "Could not analyse this solution; try again in a moment", :bad_gateway)
    end

    def create
      attrs = problem_params(custom: true)
      row = PrepProblemNote.new(attrs.merge(source: "custom", problem_slug: PrepProblemNote.unique_custom_slug(attrs[:title])))
      return render_invalid(row) unless row.save

      render json: { problem: AssessmentPrep::Problems.present(row) }, status: :created
    end

    def update
      row = find_row
      return render_not_found if row.nil?

      row.assign_attributes(problem_params(custom: row.custom?))
      return render_invalid(row) unless row.save

      render json: { problem: AssessmentPrep::Problems.present(row) }
    end

    def destroy
      row = find_row
      return render_not_found if row.nil?
      return render_error("not_deletable", "Blind 75 problems can't be deleted; set the status back to not started instead", :unprocessable_content) unless row.custom?

      row.destroy!
      head :no_content
    end

    private

    def skip_message(detail)
      case detail
      when "no_solution" then "Write a solution first"
      when "too_long" then "This solution is too long to analyse"
      else "Set OPENROUTER_API_KEY on the api service to analyse solutions"
      end
    end

    def find_row
      slug = params[:slug].to_s
      if AssessmentPrep::Bank.blind75_problems.key?(slug)
        PrepProblemNote.find_or_initialize_by(problem_slug: slug) { |row| row.source = "blind75" }
      else
        PrepProblemNote.custom.find_by(problem_slug: slug)
      end
    end

    def problem_params(custom:)
      raw = params[:problem]
      return {} unless raw.is_a?(ActionController::Parameters)

      fields = AssessmentPrep::Problems::EDITABLE_FIELDS + (custom ? AssessmentPrep::Problems::CUSTOM_FIELDS : [])
      raw.permit(*fields).to_h.symbolize_keys
    end

    def render_invalid(row)
      render_error("invalid_problem", row.errors.full_messages.to_sentence, :unprocessable_content)
    end

    def render_not_found
      render_error("not_found", "Problem not found", :not_found)
    end

    def render_error(code, message, status)
      render json: { error: { code: code, message: message } }, status: status
    end
  end
end
