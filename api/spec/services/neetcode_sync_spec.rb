require "rails_helper"

RSpec.describe NeetcodeSync do
  # A stand-in for GithubContentsClient, one level above the HTTP seam: these specs are about
  # which files the sync decides to read and write, not about request shapes.
  class FakeGithub
    attr_reader :writes, :reads

    def initialize(tree: [], files: {}, writable: true)
      @tree = tree
      @files = files
      @writable = writable
      @writes = []
      @reads = []
    end

    def repo = "owner/repo"
    def writable? = @writable
    def tree = @tree

    def read(path)
      @reads << path
      body = @files[path]
      raise GithubContentsClient::NotFoundError, path if body.nil?

      { "content" => body, "sha" => GithubContentsClient.blob_sha(body) }
    end

    def write(path:, content:, message:, sha: nil)
      @writes << { path: path, content: content, message: message, sha: sha }
      GithubContentsClient.blob_sha(content)
    end
  end

  def blob(path, content)
    { "path" => path, "type" => "blob", "sha" => GithubContentsClient.blob_sha(content) }
  end

  describe ".neetcode_slugs" do
    it "maps NeetCode's slug onto the checklist's, from the bank's own neetcode_url" do
      expect(described_class.neetcode_slugs).to include(
        "duplicate-integer" => "contains-duplicate",
        "two-integer-sum" => "two-sum",
        "anagram-groups" => "group-anagrams"
      )
    end
  end

  describe ".pull!" do
    let(:path) { "Data Structures & Algorithms/duplicate-integer/submission-9.py" }

    it "imports the highest-numbered submission and marks the problem attempted" do
      github = FakeGithub.new(
        tree: [
          blob("Data Structures & Algorithms/duplicate-integer/submission-0.py", "old"),
          blob(path, "class Solution:\n    pass"),
          blob("README.md", "#")
        ],
        files: { path => "class Solution:\n    pass" }
      )

      outcomes = described_class.pull!(client: github)

      row = PrepProblemNote.find_by(problem_slug: "contains-duplicate")
      expect(row.solution).to eq("class Solution:\n    pass\n")
      expect(row.status).to eq("attempted")
      expect(row.source).to eq("blind75")
      expect(github.reads).to eq([ path ]) # only the latest submission is fetched
      expect(outcomes.map(&:action)).to eq([ "imported" ])
    end

    it "never overwrites a solution already written in the app" do
      PrepProblemNote.create!(problem_slug: "contains-duplicate", source: "blind75",
                              status: "solved", solution: "mine\n")
      github = FakeGithub.new(tree: [ blob(path, "theirs") ], files: { path => "theirs" })

      outcomes = described_class.pull!(client: github)

      expect(PrepProblemNote.find_by(problem_slug: "contains-duplicate").solution).to eq("mine\n")
      expect(PrepProblemNote.find_by(problem_slug: "contains-duplicate").status).to eq("solved")
      expect(github.reads).to be_empty
      expect(outcomes.map(&:action)).to eq([ "kept" ])
    end

    it "ignores paths that are not submissions, and slugs the checklist does not know" do
      github = FakeGithub.new(tree: [
        blob("README.md", "#"),
        blob("waunder/arrays-hashing/two-sum.py", "x"),
        blob("Data Structures & Algorithms/some-other-problem/submission-1.py", "x")
      ])

      expect(described_class.pull!(client: github)).to eq([])
      expect(PrepProblemNote.count).to eq(0)
    end

    it "reports a failed read as one problem's failure, not the whole sync's" do
      github = FakeGithub.new(tree: [ blob(path, "x") ], files: {}) # read raises NotFound
      outcomes = described_class.pull!(client: github)
      expect(outcomes.map(&:action)).to eq([ "failed" ])
    end
  end

  describe ".push!" do
    before do
      PrepProblemNote.create!(problem_slug: "two-sum", source: "blind75", status: "solved",
                              solution: "class Solution:\n    pass\n", notes: "a note")
    end

    it "writes one file per solved problem, under its category in waunder/" do
      github = FakeGithub.new

      outcomes = described_class.push!(client: github)

      expect(outcomes.map(&:to_h)).to eq([
        { "slug" => "two-sum", "action" => "created", "detail" => "waunder/arrays-hashing/two-sum.py" }
      ])
      write = github.writes.sole
      expect(write[:path]).to eq("waunder/arrays-hashing/two-sum.py")
      expect(write[:sha]).to be_nil
      expect(write[:message]).to eq("Waunder: Two Sum (two-sum)")
      expect(write[:content]).to include("# Two Sum", "https://leetcode.com/problems/two-sum/",
                                         "class Solution:\n    pass")
    end

    it "never writes into the directory NeetCode's own sync owns" do
      github = FakeGithub.new
      described_class.push!(client: github)
      expect(github.writes.map { |w| w[:path] }).to all(start_with("waunder/"))
    end

    it "makes no commit when the file already holds exactly these bytes" do
      body = described_class.push_body(AssessmentPrep::Problems.payload["categories"]
        .flat_map { |c| c["problems"] }.find { |p| p["slug"] == "two-sum" })
      github = FakeGithub.new(tree: [ blob("waunder/arrays-hashing/two-sum.py", body) ])

      outcomes = described_class.push!(client: github)

      expect(outcomes.map(&:action)).to eq([ "unchanged" ])
      expect(github.writes).to be_empty
    end

    it "quotes the blob it replaces when the file has drifted" do
      github = FakeGithub.new(tree: [ blob("waunder/arrays-hashing/two-sum.py", "something else") ])

      outcomes = described_class.push!(client: github)

      expect(outcomes.map(&:action)).to eq([ "updated" ])
      expect(github.writes.sole[:sha]).to eq(GithubContentsClient.blob_sha("something else"))
    end

    it "pushes only the named problem when given a slug" do
      PrepProblemNote.create!(problem_slug: "valid-anagram", source: "blind75", status: "solved",
                              solution: "pass\n")
      github = FakeGithub.new

      described_class.push!(slug: "two-sum", client: github)

      expect(github.writes.map { |w| w[:path] }).to eq([ "waunder/arrays-hashing/two-sum.py" ])
    end

    it "leaves out a problem with notes but no code" do
      PrepProblemNote.create!(problem_slug: "valid-anagram", source: "blind75",
                              status: "attempted", notes: "thinking about it")
      github = FakeGithub.new

      described_class.push!(client: github)

      expect(github.writes.map { |w| w[:path] }).to eq([ "waunder/arrays-hashing/two-sum.py" ])
    end

    it "files an owner-added problem under its own category, or other/" do
      PrepProblemNote.create!(problem_slug: "my-problem", source: "custom", title: "My Problem",
                              status: "solved", solution: "pass\n", category: "Binary Search")
      PrepProblemNote.create!(problem_slug: "no-category", source: "custom", title: "No Category",
                              status: "solved", solution: "pass\n")
      github = FakeGithub.new

      described_class.push!(client: github)

      expect(github.writes.map { |w| w[:path] }).to include(
        "waunder/binary-search/my-problem.py", "waunder/other/no-category.py"
      )
    end

    it "refuses to start without a token rather than reading the tree first" do
      github = FakeGithub.new(writable: false)
      expect { described_class.push!(client: github) }
        .to raise_error(GithubContentsClient::MissingTokenError)
    end
  end

  describe ".summarize" do
    it "counts the actions beside the per-problem list" do
      outcomes = [
        described_class::Outcome.new(slug: "a", action: "created"),
        described_class::Outcome.new(slug: "b", action: "unchanged"),
        described_class::Outcome.new(slug: "c", action: "unchanged")
      ]
      expect(described_class.summarize(outcomes)["counts"]).to eq("created" => 1, "unchanged" => 2)
    end
  end
end
