# One row per recurring maintenance task, holding the single source of truth for
# when that task last fired.
#
# Production does not run the Solid Queue recurring scheduler (RESOLVED-28 /
# config/environments/production.rb), so nothing else in the app remembers that a
# daily job already ran. Every trigger -- the in-process MaintenanceScheduler
# thread and the `GET /api/intake` fallback -- claims through this table, so two
# triggers firing in the same window still produce one run.
#
# `claim!` writes the timestamp BEFORE the caller enqueues the job. A job that
# then fails to enqueue or raises is skipped until its next window rather than
# retried on the next tick: these are daily sweeps, and a hot loop retrying a
# broken job every few minutes is worse than missing one day of it.
class ScheduledTask < ApplicationRecord
  validates :name, presence: true

  # Atomically claim the right to run `name` when it has not run since `after`.
  # Returns true to exactly one caller per window, even with concurrent ticks,
  # because the row is row-locked for the comparison and the write.
  def self.claim!(name, after:, now: Time.current)
    task = find_or_create_by!(name: name.to_s)

    task.with_lock do
      next false if task.last_run_at.present? && task.last_run_at >= after

      task.update!(last_run_at: now)
      true
    end
  rescue ActiveRecord::RecordNotUnique
    retry
  end

  def self.last_run_at(name)
    find_by(name: name.to_s)&.last_run_at
  end
end
