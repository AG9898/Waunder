module Api
  # The coding-practice checklist: the Blind 75 (config) plus problems the
  # owner added by hand, each with a status, Markdown notes and a Python
  # solution (PrepProblemNote).
  #
  #   GET    /api/prep/problems                {categories, custom, summary}
  #   GET    /api/prep/problems/report         {report: Markdown of every touched problem}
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
