require "rails_helper"

RSpec.describe MaintenanceScheduler do
  # Every example pins the clock, because the whole class is a statement about
  # what time it is. Pacific is the configured default, so these are local hours.
  def pacific(moment)
    ActiveSupport::TimeZone["America/Vancouver"].parse(moment)
  end

  around do |example|
    keys = %w[
      MAINTENANCE_TIME_ZONE MAINTENANCE_TICK_SECONDS MAINTENANCE_SCHEDULER_ENABLED
      MAINTENANCE_HOUR_DAILY_DIGEST MAINTENANCE_HOUR_EXPIRE_STALE_JOB_POSTS
      MAINTENANCE_HOUR_NEETCODE_SYNC
    ]
    original = keys.index_with { |key| ENV[key] }
    example.run
    original.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
  end

  describe ".run_due!" do
    it "fires nothing before the first task's hour" do
      expect(described_class.run_due!(now: pacific("2026-12-02 03:30:00"))).to be_empty
      expect(ScheduledTask.count).to eq(0)
    end

    it "fires the 4am sweep and the 5am GitHub sync, but not the 8am digest, at 05:00" do
      expect do
        expect(described_class.run_due!(now: pacific("2026-12-02 05:00:00")))
          .to eq(%w[expire_stale_job_posts neetcode_sync])
      end.to have_enqueued_job(ExpireStaleJobPostsJob)

      expect(ScheduledTask.last_run_at("daily_digest")).to be_nil
    end

    it "fires both once the day's later window has opened" do
      fired = described_class.run_due!(now: pacific("2026-12-02 08:00:00"))

      expect(fired).to eq(%w[expire_stale_job_posts daily_digest neetcode_sync])
    end

    it "does not fire a task twice in one day" do
      described_class.run_due!(now: pacific("2026-12-02 08:05:00"))

      expect(described_class.run_due!(now: pacific("2026-12-02 08:10:00"))).to be_empty
      expect(described_class.run_due!(now: pacific("2026-12-02 23:59:00"))).to be_empty
    end

    it "fires again in the next day's window" do
      described_class.run_due!(now: pacific("2026-12-02 08:05:00"))

      expect(described_class.run_due!(now: pacific("2026-12-03 08:05:00")))
        .to eq(%w[expire_stale_job_posts daily_digest neetcode_sync])
    end

    it "catches up a single run after a day of downtime rather than replaying windows" do
      described_class.run_due!(now: pacific("2026-11-29 08:05:00"))

      # Three days later, one tick: each task runs once, not once per missed day.
      expect(described_class.run_due!(now: pacific("2026-12-02 14:00:00")))
        .to eq(%w[expire_stale_job_posts daily_digest neetcode_sync])
      expect(described_class.run_due!(now: pacific("2026-12-02 14:05:00"))).to be_empty
    end

    it "runs a forced pass after the day's windows and consumes the rest of the day" do
      expect(described_class.run_due!(now: pacific("2026-12-02 13:00:00"), force: true))
        .to eq(%w[expire_stale_job_posts daily_digest neetcode_sync])

      expect(described_class.run_due!(now: pacific("2026-12-02 23:00:00"))).to be_empty
      expect(described_class.run_due!(now: pacific("2026-12-03 09:00:00"))).not_to be_empty
    end

    it "leaves the day's real windows intact when forced before them" do
      # A forced run at 01:00 has not covered the 04:00 sweep or the 08:00
      # digest, so the scheduled pass still happens. Only a force inside or
      # after a window consumes it.
      described_class.run_due!(now: pacific("2026-12-02 01:00:00"), force: true)

      expect(described_class.run_due!(now: pacific("2026-12-02 09:00:00")))
        .to eq(%w[expire_stale_job_posts daily_digest neetcode_sync])
    end

    it "performs inline instead of enqueuing when asked" do
      expect(DailyDigestJob).to receive(:perform_now).once
      expect(ExpireStaleJobPostsJob).to receive(:perform_now).once
      expect(SyncNeetcodeSolutionsJob).to receive(:perform_now).once

      expect do
        described_class.run_due!(now: pacific("2026-12-02 09:00:00"), inline: true)
      end.not_to have_enqueued_job
    end

    it "honours a per-task hour override" do
      ENV["MAINTENANCE_HOUR_DAILY_DIGEST"] = "19"
      ENV["MAINTENANCE_HOUR_NEETCODE_SYNC"] = "22"

      expect(described_class.run_due!(now: pacific("2026-12-02 09:00:00")))
        .to eq(%w[expire_stale_job_posts])
      expect(described_class.run_due!(now: pacific("2026-12-02 19:00:00")))
        .to eq(%w[daily_digest])
      expect(described_class.run_due!(now: pacific("2026-12-02 22:00:00")))
        .to eq(%w[neetcode_sync])
    end
  end

  describe ".target_at" do
    let(:digest) { described_class::TASKS.find { |task| task.name == "daily_digest" } }

    it "resolves the hour in the configured zone, not UTC" do
      now = pacific("2026-12-02 09:00:00")
      target = described_class.target_at(digest, now: now)

      expect(target.in_time_zone("America/Vancouver").hour).to eq(8)
      # The point of the class: 8am local is NOT 8am UTC, which is what
      # config/recurring.yml asked for and would have pushed the digest in the
      # middle of the owner's night. Derived rather than hardcoded, because the
      # container's tzdata decides the offset -- BC went to permanent -07:00 in
      # tzdata 2026f, so pinning a UTC hour here would pin a tzdata release.
      expect(target.utc.hour).to eq((8 - target.utc_offset / 3_600) % 24)
      expect(target.utc.hour).not_to eq(8)
    end

    it "follows MAINTENANCE_TIME_ZONE" do
      ENV["MAINTENANCE_TIME_ZONE"] = "America/Toronto"

      target = described_class.target_at(digest, now: pacific("2026-12-02 09:00:00"))

      expect(target.in_time_zone("America/Toronto").hour).to eq(8)
    end

    it "falls back to the default zone when the name is unknown" do
      ENV["MAINTENANCE_TIME_ZONE"] = "Mars/Olympus"

      expect(described_class.time_zone.name).to eq(described_class::DEFAULT_TIME_ZONE)
    end
  end

  describe ".tick_seconds" do
    it "clamps a too-eager tick to 30 seconds" do
      ENV["MAINTENANCE_TICK_SECONDS"] = "1"

      expect(described_class.tick_seconds).to eq(30)
    end

    it "falls back to the default when unparseable" do
      ENV["MAINTENANCE_TICK_SECONDS"] = "soon"

      expect(described_class.tick_seconds).to eq(described_class::DEFAULT_TICK_SECONDS)
    end
  end

  describe ".enabled?" do
    it "is on when explicitly enabled, whatever the process" do
      ENV["MAINTENANCE_SCHEDULER_ENABLED"] = "true"

      expect(described_class.enabled?).to be(true)
    end

    it "is off when explicitly disabled even inside a server" do
      ENV["MAINTENANCE_SCHEDULER_ENABLED"] = "false"
      allow(described_class).to receive(:server_process?).and_return(true)

      expect(described_class.enabled?).to be(false)
    end

    it "defaults to the web server only, so this spec run owns no window" do
      ENV.delete("MAINTENANCE_SCHEDULER_ENABLED")

      expect(described_class.enabled?).to be(false)
      expect(described_class.running?).to be(false)
    end
  end

  describe ".tick" do
    it "logs and survives a failing tick so the thread outlives one bad day" do
      allow(described_class).to receive(:run_due!).and_raise(ActiveRecord::StatementInvalid, "boom")
      expect(Rails.logger).to receive(:error).with(/MaintenanceScheduler tick failed/)

      expect { described_class.send(:tick) }.not_to raise_error
    end
  end
end
