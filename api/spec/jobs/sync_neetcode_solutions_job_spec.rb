require "rails_helper"

RSpec.describe SyncNeetcodeSolutionsJob do
  around do |example|
    original = ENV["GITHUB_TOKEN"]
    example.run
  ensure
    original.nil? ? ENV.delete("GITHUB_TOKEN") : ENV["GITHUB_TOKEN"] = original
  end

  it "pushes solutions to the repository when a token is configured" do
    ENV["GITHUB_TOKEN"] = "ghp_test"
    allow(NeetcodeSync).to receive(:push!).and_return(
      [ NeetcodeSync::Outcome.new(slug: "two-sum", action: "created") ]
    )

    described_class.perform_now

    expect(NeetcodeSync).to have_received(:push!)
  end

  it "does nothing at all without a token, rather than raising every night" do
    ENV.delete("GITHUB_TOKEN")
    allow(NeetcodeSync).to receive(:push!)

    expect { described_class.perform_now }.not_to raise_error
    expect(NeetcodeSync).not_to have_received(:push!)
  end

  it "swallows a GitHub failure so one bad night does not break the schedule" do
    ENV["GITHUB_TOKEN"] = "ghp_test"
    allow(NeetcodeSync).to receive(:push!)
      .and_raise(GithubContentsClient::RequestError.new("GitHub request failed with status 403", status: 403))

    expect { described_class.perform_now }.not_to raise_error
  end

  it "only ever pushes; importing submissions stays owner-driven" do
    ENV["GITHUB_TOKEN"] = "ghp_test"
    allow(NeetcodeSync).to receive(:push!).and_return([])
    allow(NeetcodeSync).to receive(:pull!)

    described_class.perform_now

    expect(NeetcodeSync).not_to have_received(:pull!)
  end
end
