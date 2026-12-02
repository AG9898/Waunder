require "rails_helper"

RSpec.describe ScheduledTask do
  it "claims a task that has never run" do
    expect(described_class.claim!("daily_digest", after: 1.hour.ago)).to be(true)
    expect(described_class.last_run_at("daily_digest")).to be_present
  end

  it "refuses a second claim inside the same window" do
    now = Time.current
    window_opened_at = now - 10.minutes

    expect(described_class.claim!("daily_digest", after: window_opened_at, now: now)).to be(true)
    expect(described_class.claim!("daily_digest", after: window_opened_at, now: now)).to be(false)
  end

  it "claims again once a later window opens" do
    yesterday = 1.day.ago

    described_class.claim!("daily_digest", after: yesterday - 1.hour, now: yesterday)

    expect(described_class.claim!("daily_digest", after: 1.hour.ago)).to be(true)
  end

  it "records the claim timestamp rather than the window start" do
    now = Time.zone.parse("2026-12-02 04:07:00")

    described_class.claim!("expire_stale_job_posts", after: now - 7.minutes, now: now)

    expect(described_class.last_run_at("expire_stale_job_posts")).to be_within(1.second).of(now)
  end

  it "keeps one row per task name" do
    described_class.claim!("daily_digest", after: 1.hour.ago)
    described_class.claim!("daily_digest", after: 1.minute.from_now)

    expect(described_class.where(name: "daily_digest").count).to eq(1)
  end

  it "tracks tasks independently" do
    described_class.claim!("daily_digest", after: 1.hour.ago)

    expect(described_class.claim!("expire_stale_job_posts", after: 1.hour.ago)).to be(true)
  end

  it "reports no last run for an unknown task" do
    expect(described_class.last_run_at("nope")).to be_nil
  end
end
