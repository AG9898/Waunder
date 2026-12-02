require "rails_helper"
require_relative "../support/container_gem_env"

RSpec.describe "bin/cleanup-off-scope-job-posts" do
  include ContainerGemEnv

  it "boots through Bundler before loading pinned default gems and emits a dry-run report" do
    stdout, stderr, status = run_container_executable(
      "bin/cleanup-off-scope-job-posts", "--dry-run", "--sample-limit", "0"
    )

    expect(status).to be_success, stderr
    expect(JSON.parse(stdout)).to include(
      "dry_run" => true,
      "policy" => JobPostTitleScreen::POLICY_VERSION,
      "removed" => 0
    )
  end
end
