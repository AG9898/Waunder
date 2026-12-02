# Start the daily-job scheduler thread inside the web server.
#
# `config/recurring.yml` cannot do this: production does not run the Solid Queue
# supervisor, so nothing reads that file. See MaintenanceScheduler for why the
# schedule lives in-process and how it avoids double-firing.
Rails.application.config.after_initialize do
  next unless MaintenanceScheduler.enabled?

  MaintenanceScheduler.start!
  Rails.logger.info(
    "MaintenanceScheduler started tick=#{MaintenanceScheduler.tick_seconds}s " \
      "zone=#{MaintenanceScheduler.time_zone.name}"
  )
end
