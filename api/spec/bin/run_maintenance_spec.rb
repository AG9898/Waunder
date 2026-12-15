require "rails_helper"
require_relative "../support/container_gem_env"

RSpec.describe "bin/run-maintenance" do
  include ContainerGemEnv

  # --status only: a spec run must never claim a production-shaped window, and
  # the executable's own run path is covered by MaintenanceScheduler's specs.
  it "reports the schedule without running or claiming anything" do
    stdout, stderr, status = run_container_executable("bin/run-maintenance", "--status")

    expect(status).to be_success, stderr
    report = JSON.parse(stdout)
    expect(report).to include("time_zone", "tick_seconds", "scheduler_enabled")
    expect(report["schedule"].map { |task| task["name"] })
      .to eq(%w[expire_stale_job_posts daily_digest neetcode_sync])
    expect(report["schedule"].map { |task| task["job"] })
      .to eq(%w[ExpireStaleJobPostsJob DailyDigestJob SyncNeetcodeSolutionsJob])
    expect(report).not_to have_key("fired")
    expect(ScheduledTask.count).to eq(0)
  end
end
