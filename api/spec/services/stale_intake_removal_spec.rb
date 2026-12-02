require "rails_helper"

RSpec.describe StaleIntakeRemoval do
  def job_post(created_at:, lifecycle_state: "active", source: "linkedin", title: "AI Engineer")
    JobPost.create!(
      company: Company.create!(name: "#{title} #{created_at.to_i} Co"),
      title: title,
      source: source,
      lifecycle_state: lifecycle_state,
      scoring_status: "scored",
      created_at: created_at
    )
  end

  it "reports matches without writing in dry-run mode" do
    old = job_post(created_at: 40.days.ago)
    recent = job_post(created_at: 10.days.ago)

    result = described_class.new(older_than_days: 28).call

    expect(result.dry_run).to be(true)
    expect(result.scanned).to eq(1)
    expect(result.would_remove).to eq(1)
    expect(result.removed).to eq(0)
    expect(old.reload.lifecycle_state).to eq("active")
    expect(recent.reload.lifecycle_state).to eq("active")
    expect(JobPostAuditEvent.count).to eq(0)
  end

  it "soft-removes past the cutoff and leaves anything newer alone" do
    old = job_post(created_at: 29.days.ago)
    edge = job_post(created_at: 27.days.ago)

    result = described_class.new(older_than_days: 28, dry_run: false).call

    expect(result.removed).to eq(1)
    expect(old.reload.lifecycle_state).to eq("removed")
    expect(old.expires_at).to be_within(1.minute).of(JobPost.removed_retention_days.days.from_now)
    expect(edge.reload.lifecycle_state).to eq("active")
  end

  it "removes backlog rows as well as active ones" do
    backlog = job_post(created_at: 40.days.ago, lifecycle_state: "backlog")

    described_class.new(older_than_days: 28, dry_run: false).call

    expect(backlog.reload.lifecycle_state).to eq("removed")
  end

  it "audits each transition with its origin state and the age that selected it" do
    post = job_post(created_at: 40.days.ago, lifecycle_state: "backlog")

    described_class.new(older_than_days: 28, dry_run: false).call

    event = post.audit_events.find_by!(event_type: "lifecycle_changed")
    expect(event.metadata).to include(
      "from" => "backlog",
      "to" => "removed",
      "reason" => "age_sweep",
      "older_than_days" => 28
    )
    expect(event.metadata["purge_after"]).to be_present
  end

  it "includes posts with an Application, which the purge sweep then never deletes" do
    post = job_post(created_at: 40.days.ago)
    Application.create!(job_post: post, status: "draft")

    result = described_class.new(older_than_days: 28, dry_run: false).call

    expect(result.with_application).to eq(1)
    expect(post.reload.lifecycle_state).to eq("removed")

    expect { ExpireStaleJobPostsJob.new.perform }.not_to change(JobPost, :count)
    expect(post.reload).to be_persisted
  end

  it "leaves an already-removed row's purge deadline where it was" do
    post = job_post(created_at: 40.days.ago, lifecycle_state: "removed")
    post.update!(expires_at: 2.days.from_now)

    result = described_class.new(older_than_days: 28, dry_run: false).call

    expect(result.scanned).to eq(0)
    expect(post.reload.expires_at).to be_within(1.minute).of(2.days.from_now)
    expect(post.audit_events).to be_empty
  end

  it "can spare owner-imported posts" do
    manual = job_post(created_at: 40.days.ago, source: "manual")
    inbound = job_post(created_at: 40.days.ago, source: "glassdoor")

    result = described_class.new(older_than_days: 28, dry_run: false, include_manual: false).call

    expect(result.by_source).to eq("glassdoor" => 1)
    expect(manual.reload.lifecycle_state).to eq("active")
    expect(inbound.reload.lifecycle_state).to eq("removed")
  end

  it "counts candidates by source so a dry run shows what it would touch" do
    job_post(created_at: 40.days.ago, source: "linkedin")
    job_post(created_at: 41.days.ago, source: "linkedin")
    job_post(created_at: 42.days.ago, source: "glassdoor")

    result = described_class.new(older_than_days: 28).call

    expect(result.by_source).to eq("linkedin" => 2, "glassdoor" => 1)
  end
end
