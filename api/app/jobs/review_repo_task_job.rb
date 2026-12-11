# Writes the LLM review of a graded repository-task attempt into its frozen
# result (AssessmentPrep::RepoTask::Reviewer). The score is already stored, so
# this only fills result["review"]; the PWA polls until the status leaves
# "pending". Runs once per grade and is never retried automatically.
class ReviewRepoTaskJob < ApplicationJob
  queue_as :default

  def perform(attempt_id)
    attempt = PrepAttempt.find_by(id: attempt_id)
    return unless attempt&.completed? && attempt.result.dig("review", "status") == "pending"

    review = AssessmentPrep::RepoTask::Reviewer.new(attempt).call
    attempt.with_lock do
      attempt.update!(result: attempt.result.merge("review" => review))
    end
    Rails.logger.info("ReviewRepoTaskJob complete attempt_id=#{attempt.id} status=#{review['status']}")
  end
end
