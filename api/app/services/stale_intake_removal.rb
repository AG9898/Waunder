# Owner-driven bulk soft-removal of intake older than a given age.
#
# Distinct from ExpireStaleJobPostsJob, which auto-*backlogs* untouched `active`
# posts at JOB_INTAKE_STALE_AFTER_DAYS and never touches a post the owner has
# acted on. This is the blunter instrument the owner asks for directly: every
# post past the cutoff goes to `removed`, including ones with an Application,
# because a months-old posting is not worth keeping in the working set whether
# or not it was applied to.
#
# "Removed" is still the soft-delete: each row gets a REMOVED_JOB_RETENTION_DAYS
# `expires_at` and stays restorable until the maintenance sweep purges it. Rows
# with an Application are never purged by that sweep (RESOLVED-22), so applied
# history survives the retention window; only the untouched rows actually leave.
#
# Every transition writes the same `lifecycle_changed` audit event the API
# writes, with `reason: "age_sweep"` and the age that selected it, so the board
# can explain why a post left the feed.
class StaleIntakeRemoval
  REASON = "age_sweep".freeze

  Result = Struct.new(
    :dry_run, :older_than_days, :cutoff, :include_manual,
    :scanned, :removed, :would_remove, :with_application, :by_source,
    keyword_init: true
  ) do
    def to_h
      super.transform_values { |value| value.is_a?(Time) ? value.iso8601 : value }
    end
  end

  def initialize(older_than_days:, dry_run: true, include_manual: true)
    @older_than_days = Integer(older_than_days)
    @dry_run = dry_run
    @include_manual = include_manual
  end

  def call
    cutoff = @older_than_days.days.ago
    scope = candidates(cutoff)

    by_source = scope.group(:source).count
    with_application = scope.where(id: Application.select(:job_post_id)).count
    scanned = scope.count

    removed = @dry_run ? 0 : remove_all!(scope)

    Result.new(
      dry_run: @dry_run,
      older_than_days: @older_than_days,
      cutoff: cutoff,
      include_manual: @include_manual,
      scanned: scanned,
      removed: removed,
      would_remove: @dry_run ? scanned : 0,
      with_application: with_application,
      by_source: by_source
    )
  end

  private

  # Already-removed rows are skipped rather than re-stamped: re-running must not
  # push an existing purge deadline further out.
  def candidates(cutoff)
    scope = JobPost.where(created_at: ..cutoff).where.not(lifecycle_state: "removed")
    @include_manual ? scope : scope.where.not(source: "manual")
  end

  def remove_all!(scope)
    count = 0
    expires_at = JobPost.removed_retention_days.days.from_now

    scope.find_each do |job_post|
      JobPost.transaction do
        previous = job_post.lifecycle_state
        job_post.update!(lifecycle_state: "removed", expires_at: expires_at)
        job_post.audit_events.create!(
          event_type: "lifecycle_changed",
          metadata: {
            "from" => previous,
            "to" => "removed",
            "reason" => REASON,
            "older_than_days" => @older_than_days,
            "purge_after" => job_post.expires_at.iso8601
          }
        )
      end
      count += 1
    end
    count
  end
end
