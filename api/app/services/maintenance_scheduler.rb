# Drives the app's daily jobs without a resident queue scheduler.
#
# ## Why this exists
#
# Production runs Active Job on a bounded in-process async adapter and does NOT
# start the Solid Queue Puma plugin (RESOLVED-21), so `config/recurring.yml` is
# inert: nothing ever fired `DailyDigestJob`, and `ExpireStaleJobPostsJob` only
# ran when the owner happened to load the ingestion landing, because
# `GET /api/intake` was its sole trigger. This class is the trigger instead: one
# thread inside Puma that wakes every few minutes, asks whether a daily task is
# due, and enqueues it.
#
# ## Why a thread rather than a cron service
#
# One thread sleeping on a timer costs effectively nothing, which is the whole
# point of the low-cost intake mode. A Railway cron service would mean a second
# deploy target with a duplicated environment and a container start per fire,
# for two jobs a day in a single-user app.
#
# ## The schedule rule
#
# A task fires on the first tick at or after its target hour, at most once per
# calendar day in MAINTENANCE_TIME_ZONE. That gives free catch-up: if Puma was
# restarting at 04:00 the next tick still runs the sweep, and a process that
# comes up at 14:00 after a day of downtime runs each task once rather than
# replaying every window it missed.
#
# The hours default to what `config/recurring.yml` always intended, but the zone
# defaults to the owner's (Pacific) rather than UTC -- "every day at 8am" for a
# push notification means 8am where the phone is, and 8am UTC is midnight there.
#
# ## Claim before run
#
# Due-ness and the "it ran" write happen under a row lock in ScheduledTask, so
# the thread and the `GET /api/intake` fallback cannot both fire one task. The
# claim is written before the enqueue, so a job that raises is skipped until its
# next window instead of being retried every tick.
class MaintenanceScheduler
  DEFAULT_TIME_ZONE = "America/Vancouver".freeze
  DEFAULT_TICK_SECONDS = 300
  # The first tick is deliberately soon after boot -- that is what makes a
  # deploy or a restart double as a catch-up run -- but not instant, so a cold
  # Puma can serve its first requests before the scheduler touches the database.
  WARMUP_SECONDS = 30

  Task = Struct.new(:name, :job, :default_hour, keyword_init: true)

  TASKS = [
    Task.new(name: "expire_stale_job_posts", job: "ExpireStaleJobPostsJob", default_hour: 4),
    Task.new(name: "daily_digest", job: "DailyDigestJob", default_hour: 8),
    Task.new(name: "neetcode_sync", job: "SyncNeetcodeSolutionsJob", default_hour: 5)
  ].freeze

  class << self
    def time_zone
      configured = ENV.fetch("MAINTENANCE_TIME_ZONE", DEFAULT_TIME_ZONE)
      ActiveSupport::TimeZone[configured] || ActiveSupport::TimeZone[DEFAULT_TIME_ZONE]
    end

    def tick_seconds
      Integer(ENV.fetch("MAINTENANCE_TICK_SECONDS", DEFAULT_TICK_SECONDS)).clamp(30, 3_600)
    rescue ArgumentError
      DEFAULT_TICK_SECONDS
    end

    # Per-task override, e.g. MAINTENANCE_HOUR_DAILY_DIGEST=7.
    def hour_for(task)
      configured = ENV["MAINTENANCE_HOUR_#{task.name.upcase}"].presence
      return task.default_hour unless configured

      Integer(configured).clamp(0, 23)
    rescue ArgumentError
      task.default_hour
    end

    # Today's target moment for `task`, in the configured zone.
    def target_at(task, now: Time.current)
      now.in_time_zone(time_zone).beginning_of_day + hour_for(task).hours
    end

    # Claim and enqueue every task whose window has opened. Returns the names
    # fired, so a caller -- a spec, or `bin/run-maintenance` -- can report them.
    #
    # `force: true` ignores the target hour and the existing claim, for a
    # deliberate manual run. It still records the run against `now`, so a force
    # inside or after a task's window consumes it and the thread will not fire
    # that task again until tomorrow; a force before the window leaves the
    # scheduled pass to happen normally.
    #
    # `inline: true` performs the job in the calling thread instead of enqueuing
    # it. `bin/run-maintenance` needs that: the async adapter lives and dies
    # with its process, so a `rails runner` that enqueued would exit before the
    # queue thread ever picked the job up, and the run would silently do nothing.
    def run_due!(now: Time.current, force: false, inline: false)
      TASKS.each_with_object([]) do |task, fired|
        next unless due?(task, now: now, force: force)

        # Forcing claims against `now`, which no past run can satisfy.
        claim_after = force ? now : target_at(task, now: now)
        next unless ScheduledTask.claim!(task.name, after: claim_after, now: now)

        job = task.job.constantize
        inline ? job.perform_now : job.perform_later
        fired << task.name
      end
    end

    # Whether `task`'s window is open. Does not consider the recorded claim --
    # that comparison belongs to ScheduledTask, under its row lock.
    def due?(task, now: Time.current, force: false)
      force || now >= target_at(task, now: now)
    end

    # MAINTENANCE_SCHEDULER_ENABLED is a three-state switch: "true" starts the
    # thread in any process (what the Railway api service sets), "false" never
    # starts it, and an unset value falls back to "only the web server".
    def enabled?
      case ENV["MAINTENANCE_SCHEDULER_ENABLED"]
      when "true" then true
      when "false" then false
      else server_process?
      end
    end

    # A console, a `rails runner`, a rake task, or a spec run must not quietly
    # claim a day's window and leave the real process thinking it already ran.
    def server_process?
      return false if Rails.const_defined?("Console")

      Rails.const_defined?("Server")
    end

    def start!
      return false if @thread&.alive?

      @thread = Thread.new { run_loop }
      @thread.name = "maintenance-scheduler"
      true
    end

    def stop!
      @thread&.kill
      @thread = nil
      true
    end

    def running?
      @thread&.alive? || false
    end

    private

    def run_loop
      sleep(WARMUP_SECONDS)

      loop do
        tick
        sleep(tick_seconds)
      end
    end

    def tick
      Rails.application.executor.wrap do
        ActiveRecord::Base.connection_pool.with_connection do
          fired = run_due!
          Rails.logger.info("MaintenanceScheduler fired=#{fired.join(',')}") if fired.any?
        end
      end
    rescue StandardError => e
      # One bad tick must never take the schedule down for the life of the
      # process; the next tick re-reads its state from the database.
      Rails.logger.error("MaintenanceScheduler tick failed: #{e.class}: #{e.message}")
    end
  end
end
