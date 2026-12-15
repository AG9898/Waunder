# The owner's progress on one coding-practice problem: a status, Markdown notes
# and a Python solution. A `blind75` row is keyed by a slug from
# config/assessment_prep/blind75.yml (the problem itself is config, so only
# touched problems have a row). A `custom` row is a problem the owner added by
# hand and carries its own title, url, difficulty and category.
class PrepProblemNote < ApplicationRecord
  SOURCES = %w[blind75 custom].freeze
  STATUSES = %w[not_started attempted solved review].freeze
  DIFFICULTIES = %w[easy medium hard].freeze
  MAX_TEXT_BYTES = 100.kilobytes
  MAX_TITLE = 200
  MAX_URL = 2000
  MAX_CATEGORY = 100
  # Path segments the PWA and the API use next to /prep/problems/:slug.
  RESERVED_SLUGS = %w[new report sync].freeze

  before_validation :blank_optional_fields_to_nil

  validates :problem_slug, presence: true, uniqueness: true, format: { with: /\A[a-z0-9]+(?:-[a-z0-9]+)*\z/ }
  validates :source, inclusion: { in: SOURCES }
  validates :status, inclusion: { in: STATUSES }
  validates :difficulty, inclusion: { in: DIFFICULTIES }, allow_nil: true
  validates :title, length: { maximum: MAX_TITLE }
  validates :url, length: { maximum: MAX_URL }, format: { with: %r{\Ahttps?://\S+\z}i, message: "must be an http(s) URL" }, allow_nil: true
  validates :category, length: { maximum: MAX_CATEGORY }
  validate :text_sizes
  validate :source_shape

  scope :custom, -> { where(source: "custom") }
  scope :blind75, -> { where(source: "blind75") }

  def custom?
    source == "custom"
  end

  # A URL-safe slug for a new custom problem: the parameterized title, with a
  # numeric suffix when it would collide with a Blind 75 slug or another row.
  def self.unique_custom_slug(title)
    base = title.to_s.parameterize.first(80).delete_suffix("-").presence || "problem"
    taken = ->(slug) { RESERVED_SLUGS.include?(slug) || AssessmentPrep::Bank.blind75_problems.key?(slug) || exists?(problem_slug: slug) }
    return base unless taken.call(base)

    (2..).each do |n|
      candidate = "#{base}-#{n}"
      return candidate unless taken.call(candidate)
    end
  end

  private

  def blank_optional_fields_to_nil
    self.title = title.to_s.strip.presence
    self.url = url.to_s.strip.presence
    self.category = category.to_s.strip.presence
    self.difficulty = difficulty.to_s.strip.downcase.presence
    self.notes = notes.to_s
    self.solution = solution.to_s
  end

  def text_sizes
    errors.add(:notes, "is too long (100 KB max)") if notes.to_s.bytesize > MAX_TEXT_BYTES
    errors.add(:solution, "is too long (100 KB max)") if solution.to_s.bytesize > MAX_TEXT_BYTES
  end

  def source_shape
    if custom?
      errors.add(:title, "can't be blank") if title.blank?
    elsif source == "blind75" && !AssessmentPrep::Bank.blind75_problems.key?(problem_slug)
      errors.add(:problem_slug, "is not a Blind 75 problem")
    end
  end
end
