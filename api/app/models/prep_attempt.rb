# One practice run of an assessment-prep section (work simulation or work style
# survey). The answer keys never leave Rails until `status` is `completed`; after
# that `result` holds a self-contained review snapshot (see AssessmentPrep::Scoring).
class PrepAttempt < ApplicationRecord
  KINDS = %w[work_simulation work_style].freeze
  STATUSES = %w[in_progress completed].freeze

  validates :kind, inclusion: { in: KINDS }
  validates :status, inclusion: { in: STATUSES }
  validates :seed, :started_at, presence: true
  validate :layout_shape

  scope :recent_first, -> { order(created_at: :desc, id: :desc) }

  def completed?
    status == "completed"
  end

  def deadline_at
    return nil if time_limit_seconds.blank?

    started_at + time_limit_seconds.seconds
  end

  private

  def layout_shape
    errors.add(:layout, "must be an array") unless layout.is_a?(Array)
    errors.add(:responses, "must be an object") unless responses.is_a?(Hash)
    errors.add(:result, "must be an object") unless result.is_a?(Hash)
  end
end
