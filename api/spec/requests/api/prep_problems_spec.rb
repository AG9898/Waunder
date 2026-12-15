require "rails_helper"

RSpec.describe "Api prep problems", type: :request do
  around do |example|
    env = { "APP_SHARED_SECRET" => "correct-passphrase", "SESSION_SECRET" => "session-signing-secret" }
    original = env.keys.to_h { |key| [ key, ENV[key] ] }
    env.each { |key, value| ENV[key] = value }
    AssessmentPrep::Bank.reset!
    example.run
  ensure
    original.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
  end

  def sign_in!
    post "/api/session", params: { passphrase: "correct-passphrase" }
    expect(response).to have_http_status(:ok)
  end

  def json
    JSON.parse(response.body)
  end

  it "requires owner authentication for every endpoint" do
    get "/api/prep/problems"
    expect(response).to have_http_status(:unauthorized)
    get "/api/prep/problems/report"
    expect(response).to have_http_status(:unauthorized)
    patch "/api/prep/problems/two-sum", params: { problem: { status: "solved" } }, as: :json
    expect(response).to have_http_status(:unauthorized)
    post "/api/prep/problems", params: { problem: { title: "X" } }, as: :json
    post "/api/prep/problems/sync", params: { sync: { direction: "push" } }, as: :json
    expect(response).to have_http_status(:unauthorized)
    expect(response).to have_http_status(:unauthorized)
    delete "/api/prep/problems/x"
    expect(response).to have_http_status(:unauthorized)
    expect(PrepProblemNote.count).to eq(0)
  end

  it "serves the checklist grouped by category with an empty custom list and a summary" do
    sign_in!
    get "/api/prep/problems"

    expect(response).to have_http_status(:ok)
    expect(json["categories"].size).to eq(18)
    expect(json["categories"].sum { |c| c["problems"].size }).to eq(75)
    expect(json["categories"].first["problems"].first.keys).to contain_exactly(
      "slug", "source", "title", "category", "difficulty", "leetcode_url", "neetcode_url", "checks", "url", "status", "notes", "solution", "analysis", "updated_at"
    )
    # The PWA seeds its Run panel from these, so an empty list is a broken feature, not a
    # tidy default — assert the values reach the client, not just that the key exists.
    first = json["categories"].first["problems"].first
    expect(first["checks"]).to be_present
    expect(first["checks"]).to all(be_a(String).and(include("Solution()")))
    expect(json["custom"]).to eq([])
    expect(json["summary"]).to include("total" => 75, "by_status" => include("not_started" => 75))
  end

  it "upserts a Blind 75 problem, keeping fields that were not sent" do
    sign_in!
    patch "/api/prep/problems/two-sum", params: { problem: { status: "attempted", notes: "# Idea\nhash map" } }, as: :json
    expect(response).to have_http_status(:ok)
    expect(json["problem"]).to include("slug" => "two-sum", "status" => "attempted", "notes" => "# Idea\nhash map", "solution" => "")

    patch "/api/prep/problems/two-sum", params: { problem: { solution: "def two_sum(): pass" } }, as: :json
    expect(json["problem"]).to include("status" => "attempted", "notes" => "# Idea\nhash map", "solution" => "def two_sum(): pass")
    expect(PrepProblemNote.count).to eq(1)

    patch "/api/prep/problems/two-sum", params: { problem: { title: "Renamed", source: "custom" } }, as: :json
    expect(PrepProblemNote.sole).to have_attributes(source: "blind75", title: nil)
  end

  it "rejects an unknown slug, a bad status and oversized text" do
    sign_in!
    patch "/api/prep/problems/not-a-problem", params: { problem: { status: "solved" } }, as: :json
    expect(response).to have_http_status(:not_found)

    patch "/api/prep/problems/two-sum", params: { problem: { status: "done" } }, as: :json
    expect(response).to have_http_status(:unprocessable_content)
    expect(json.dig("error", "code")).to eq("invalid_problem")

    patch "/api/prep/problems/two-sum", params: { problem: { solution: "x" * (100.kilobytes + 1) } }, as: :json
    expect(response).to have_http_status(:unprocessable_content)
    expect(PrepProblemNote.count).to eq(0)
  end

  it "adds, edits, lists and deletes a custom problem" do
    sign_in!
    post "/api/prep/problems", params: { problem: { title: "Koko Eating Bananas", url: "https://leetcode.com/problems/koko-eating-bananas/",
                                                    difficulty: "medium", category: "Binary Search", status: "attempted", solution: "pass" } }, as: :json
    expect(response).to have_http_status(:created)
    expect(json["problem"]).to include("slug" => "koko-eating-bananas", "source" => "custom", "difficulty" => "medium", "solution" => "pass")

    post "/api/prep/problems", params: { problem: { title: "Two Sum" } }, as: :json
    expect(json["problem"]["slug"]).to eq("two-sum-2")

    patch "/api/prep/problems/koko-eating-bananas", params: { problem: { title: "Koko", status: "solved" } }, as: :json
    expect(json["problem"]).to include("slug" => "koko-eating-bananas", "title" => "Koko", "status" => "solved")

    get "/api/prep/problems"
    expect(json["custom"].map { |p| p["slug"] }).to eq(%w[two-sum-2 koko-eating-bananas])
    expect(json["summary"]).to include("total" => 77, "blind75" => include("total" => 75))
    expect(json.dig("summary", "by_status", "solved")).to eq(1)

    delete "/api/prep/problems/koko-eating-bananas"
    expect(response).to have_http_status(:no_content)
    expect(PrepProblemNote.custom.pluck(:problem_slug)).to eq(%w[two-sum-2])
  end

  it "requires a title for a custom problem and refuses to delete a Blind 75 problem" do
    sign_in!
    post "/api/prep/problems", params: { problem: { title: "  " } }, as: :json
    expect(response).to have_http_status(:unprocessable_content)

    delete "/api/prep/problems/two-sum"
    expect(response).to have_http_status(:unprocessable_content)
    expect(json.dig("error", "code")).to eq("not_deletable")

    delete "/api/prep/problems/nope"
    expect(response).to have_http_status(:not_found)
  end

  it "serves the touched problems as a Markdown report" do
    sign_in!
    patch "/api/prep/problems/valid-anagram", params: { problem: { status: "review", solution: "return sorted(s) == sorted(t)" } }, as: :json

    get "/api/prep/problems/report"
    expect(response).to have_http_status(:ok)
    expect(json["report"]).to include("### Valid Anagram (easy, review)", "```python\nreturn sorted(s) == sorted(t)\n```")
  end

  describe "POST /api/prep/problems/:slug/analysis" do
    it "analyses the saved solution and returns the problem carrying it" do
      PrepProblemNote.create!(problem_slug: "two-sum", source: "blind75", status: "solved",
                              solution: "class Solution:\n    pass\n")
      sign_in!
      allow(AssessmentPrep::SolutionAnalyzer).to receive(:call) do |row|
        row.update!(analysis: { "time_complexity" => "O(n)", "space_complexity" => "O(n)",
                                "solution_digest" => AssessmentPrep::SolutionAnalyzer.digest(row.solution) })
        AssessmentPrep::SolutionAnalyzer::Result.new(status: "analyzed")
      end

      post "/api/prep/problems/two-sum/analysis", as: :json

      expect(response).to have_http_status(:ok)
      expect(json.dig("problem", "analysis")).to include(
        "time_complexity" => "O(n)", "space_complexity" => "O(n)", "stale" => false
      )
    end

    it "flags an analysis the solution has moved on from, rather than hiding it" do
      PrepProblemNote.create!(problem_slug: "two-sum", source: "blind75", status: "solved",
                              solution: "new code\n",
                              analysis: { "time_complexity" => "O(n^2)",
                                          "solution_digest" => AssessmentPrep::SolutionAnalyzer.digest("old code") })
      sign_in!

      get "/api/prep/problems"

      analysis = json["categories"].flat_map { |c| c["problems"] }.find { |p| p["slug"] == "two-sum" }["analysis"]
      expect(analysis).to include("time_complexity" => "O(n^2)", "stale" => true)
    end

    it "serves no analysis for a problem that has none" do
      sign_in!
      get "/api/prep/problems"
      expect(json["categories"].first["problems"].first["analysis"]).to be_nil
    end

    it "says what to do when there is nothing to analyse or no key" do
      sign_in!
      allow(AssessmentPrep::SolutionAnalyzer).to receive(:call)
        .and_return(AssessmentPrep::SolutionAnalyzer::Result.new(status: "skipped", detail: "no_solution"))

      post "/api/prep/problems/two-sum/analysis", as: :json

      expect(response).to have_http_status(:service_unavailable)
      expect(json.dig("error", "code")).to eq("analysis_unavailable")
      expect(json.dig("error", "message")).to eq("Write a solution first")
    end

    it "reports an LLM failure as a gateway error, never a 500" do
      sign_in!
      allow(AssessmentPrep::SolutionAnalyzer).to receive(:call)
        .and_return(AssessmentPrep::SolutionAnalyzer::Result.new(status: "failed", detail: "RequestError"))

      post "/api/prep/problems/two-sum/analysis", as: :json

      expect(response).to have_http_status(:bad_gateway)
      expect(json.dig("error", "code")).to eq("analysis_failed")
    end

    it "404s for a slug that is not a problem" do
      sign_in!
      post "/api/prep/problems/not-a-problem/analysis", as: :json
      expect(response).to have_http_status(:not_found)
    end
  end

  describe "POST /api/prep/problems/sync" do
    around do |example|
      original = ENV["GITHUB_TOKEN"]
      example.run
    ensure
      original.nil? ? ENV.delete("GITHUB_TOKEN") : ENV["GITHUB_TOKEN"] = original
    end

    it "pushes through NeetcodeSync and reports what each problem did" do
      ENV["GITHUB_TOKEN"] = "ghp_test"
      sign_in!
      allow(NeetcodeSync).to receive(:push!).and_return(
        [ NeetcodeSync::Outcome.new(slug: "two-sum", action: "created", detail: "waunder/arrays-hashing/two-sum.py") ]
      )

      post "/api/prep/problems/sync", params: { sync: { direction: "push", slug: "two-sum" } }, as: :json

      expect(response).to have_http_status(:ok)
      expect(json["direction"]).to eq("push")
      expect(json["counts"]).to eq("created" => 1)
      expect(json["problems"].first).to include("slug" => "two-sum", "action" => "created")
      expect(NeetcodeSync).to have_received(:push!).with(hash_including(slug: "two-sum"))
    end

    it "defaults to push and rejects any other direction" do
      ENV["GITHUB_TOKEN"] = "ghp_test"
      sign_in!
      allow(NeetcodeSync).to receive(:push!).and_return([])

      post "/api/prep/problems/sync", params: {}, as: :json
      expect(json["direction"]).to eq("push")

      post "/api/prep/problems/sync", params: { sync: { direction: "sideways" } }, as: :json
      expect(response).to have_http_status(:unprocessable_content)
      expect(json.dig("error", "code")).to eq("invalid_direction")
    end

    it "pulls when asked" do
      sign_in!
      allow(NeetcodeSync).to receive(:pull!).and_return([])

      post "/api/prep/problems/sync", params: { sync: { direction: "pull" } }, as: :json

      expect(response).to have_http_status(:ok)
      expect(json["direction"]).to eq("pull")
      expect(NeetcodeSync).to have_received(:pull!)
    end

    it "says a push needs a token rather than failing opaquely" do
      ENV.delete("GITHUB_TOKEN")
      sign_in!

      post "/api/prep/problems/sync", params: { sync: { direction: "push" } }, as: :json

      expect(response).to have_http_status(:service_unavailable)
      expect(json.dig("error", "code")).to eq("github_not_configured")
    end

    it "reports a GitHub failure as a gateway error, never a 500" do
      ENV["GITHUB_TOKEN"] = "ghp_test"
      sign_in!
      allow(NeetcodeSync).to receive(:push!).and_raise(GithubContentsClient::RequestError.new("GitHub request failed with status 403", status: 403))

      post "/api/prep/problems/sync", params: { sync: { direction: "push" } }, as: :json

      expect(response).to have_http_status(:bad_gateway)
      expect(json.dig("error", "code")).to eq("github_failed")
    end

    it "never treats sync as a problem slug" do
      sign_in!
      patch "/api/prep/problems/sync", params: { problem: { status: "solved" } }, as: :json
      expect(response).to have_http_status(:not_found)
      expect(PrepProblemNote.exists?(problem_slug: "sync")).to be(false)
    end
  end
end
