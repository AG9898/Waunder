# The complexity analysis of a solution (AssessmentPrep::SolutionAnalyzer): time and space
# complexity, the reasoning behind them, and any correctness concerns the model saw. Cached on
# the row so re-reading a problem costs no LLM call; cleared whenever the solution changes.
class AddAnalysisToPrepProblemNotes < ActiveRecord::Migration[8.1]
  def change
    add_column :prep_problem_notes, :analysis, :jsonb
    add_check_constraint :prep_problem_notes, "analysis IS NULL OR jsonb_typeof(analysis) = 'object'",
                         name: "prep_problem_notes_analysis_object"
  end
end
