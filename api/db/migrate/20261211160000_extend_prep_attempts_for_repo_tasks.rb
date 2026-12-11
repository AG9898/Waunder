# The AI-assisted repository task: a third practice kind with a `grading` state
# (files frozen, hidden tests released to the browser runner) and the assistant
# chat transcript, kept for the post-submit review and later agent review.
class ExtendPrepAttemptsForRepoTasks < ActiveRecord::Migration[8.1]
  def change
    add_column :prep_attempts, :transcript, :jsonb, null: false, default: []

    remove_check_constraint :prep_attempts, "kind IN ('work_simulation', 'work_style')", name: "prep_attempts_kind_check"
    add_check_constraint :prep_attempts, "kind IN ('work_simulation', 'work_style', 'repo_task')", name: "prep_attempts_kind_check"

    remove_check_constraint :prep_attempts, "status IN ('in_progress', 'completed')", name: "prep_attempts_status_check"
    add_check_constraint :prep_attempts, "status IN ('in_progress', 'grading', 'completed')", name: "prep_attempts_status_check"
  end
end
