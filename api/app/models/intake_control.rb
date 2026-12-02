class IntakeControl < ApplicationRecord
  MAINTENANCE_INTERVAL = 1.day

  def self.current
    find_or_create_by!(id: 1)
  rescue ActiveRecord::RecordNotUnique
    retry
  end

  def pause!
    update!(enabled: false, paused_at: Time.current)
  end

  def resume!
    update!(enabled: true, resumed_at: Time.current)
  end

  # Request-triggered fallback for the daily schedule.
  #
  # MaintenanceScheduler's thread is the primary trigger; this read-path hook
  # stays because it costs one locked row read and covers the window where Puma
  # has just restarted. Both go through the same ScheduledTask claim, so a tick
  # and a page load in the same minute still produce one run -- which is why
  # this no longer compares its own `last_maintenance_at` to decide. That column
  # is now a human-readable record of the last time this path saw work.
  def schedule_maintenance_if_due!
    fired = MaintenanceScheduler.run_due!
    return false if fired.empty?

    update!(last_maintenance_at: Time.current)
    true
  end
end
