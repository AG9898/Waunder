require "rails_helper"

RSpec.describe "Api assessment prep: repository task", type: :request do
  REPO_TASK_AUTH_ENV = {
    "APP_SHARED_SECRET" => "correct-passphrase",
    "SESSION_SECRET" => "session-signing-secret"
  }.freeze

  # Stands in for OpenrouterClient: records the prompt and returns a canned answer.
  class FakePrepClient
    attr_reader :model, :calls

    def initialize(answer)
      @answer = answer
      @model = "fake/model"
      @calls = []
    end

    def complete_json(messages, temperature:)
      @calls << messages
      @answer
    end
  end

  around do |example|
    original_env = REPO_TASK_AUTH_ENV.keys.to_h { |key| [ key, ENV[key] ] }
    REPO_TASK_AUTH_ENV.each { |key, value| ENV[key] = value }
    AssessmentPrep::Bank.use_dir(Rails.root.join("spec/fixtures/assessment_prep"))
    example.run
  ensure
    AssessmentPrep::Bank.use_dir(nil)
    original_env.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
  end

  before do
    post "/api/session", params: { passphrase: "correct-passphrase" }
    expect(response).to have_http_status(:ok)
  end

  def json
    JSON.parse(response.body)
  end

  def start(mode = "read_only")
    post "/api/prep/attempts", params: { attempt: { kind: "repo_task", scenario: "fx-calc", assistant_mode: mode } }, as: :json
    expect(response).to have_http_status(:created)
    json["attempt"]
  end

  let(:fixed_ops) { "def add(a, b):\n    return a + b\n\n\ndef mul(a, b):\n    return a + b\n" }

  def hidden_results(b1:, b2:, regression: true)
    outcome = ->(ok) { ok ? "passed" : "failed" }
    {
      visible: [ { nodeid: "tests/test_ops.py::test_add", outcome: "passed" } ],
      hidden: [
        { nodeid: "_hidden/test_hidden_ops.py::test_b1_add", outcome: outcome.(b1) },
        { nodeid: "_hidden/test_hidden_ops.py::test_b1_add_negative", outcome: outcome.(b1) },
        { nodeid: "_hidden/test_hidden_ops.py::test_b2_mul", outcome: outcome.(b2), message: "assert 6 == 9" },
        { nodeid: "_hidden/test_hidden_ops.py::test_regression_mul_zero", outcome: outcome.(regression) }
      ]
    }
  end

  it "lists the scenarios and assistant modes in the overview" do
    get "/api/prep"

    repo = json.dig("prep", "repo_task")
    expect(repo["scenarios"]).to eq([ { "slug" => "fx-calc", "title" => "Fixture calculator", "summary" => "A tiny calculator used by the specs.", "difficulty" => "easy" } ])
    expect(repo["assistant_modes"].map { |m| m["id"] }).to eq(%w[read_only edit])
  end

  it "requires a known scenario and assistant mode" do
    post "/api/prep/attempts", params: { attempt: { kind: "repo_task", scenario: "nope", assistant_mode: "edit" } }, as: :json
    expect(response).to have_http_status(:unprocessable_content)

    post "/api/prep/attempts", params: { attempt: { kind: "repo_task", scenario: "fx-calc", assistant_mode: "autopilot" } }, as: :json
    expect(response).to have_http_status(:unprocessable_content)
  end

  it "hands out the starter repo with the visible tests only, and no secret notes" do
    attempt = start

    expect(attempt["files"].keys).to contain_exactly("calc/__init__.py", "calc/ops.py", "tests/test_ops.py")
    expect(attempt["deadline_at"]).to be_present
    expect(attempt["assistant_mode"]).to eq("read_only")
    expect(attempt).not_to have_key("hidden_tests")
    expect(response.body).not_to include("SECRET-ROOT-CAUSE", "SECRET-FIX-NOTES", "test_b1_add", "reference")
  end

  it "autosaves files and test runs, refusing paths outside the workspace" do
    attempt = start

    patch "/api/prep/attempts/#{attempt['id']}", params: {
      attempt: { responses: { files: { "calc/ops.py" => fixed_ops, "../escape.py" => "x", "_hidden/t.py" => "x" }, test_runs: 2 } }
    }, as: :json
    expect(response).to have_http_status(:ok)

    get "/api/prep/attempts/#{attempt['id']}"
    expect(json.dig("attempt", "files")).to eq("calc/ops.py" => fixed_ops)
    expect(json.dig("attempt", "test_runs")).to eq(2)
  end

  it "runs the read-only assistant on the open file and ignores any edits it proposes" do
    attempt = start("read_only")
    client = FakePrepClient.new({ "reply" => "Line 2 subtracts.", "edits" => [ { "path" => "calc/ops.py", "content" => "hacked" } ] })
    allow(OpenrouterClient).to receive(:new).and_return(client)

    post "/api/prep/attempts/#{attempt['id']}/assistant",
         params: { message: "Why does add fail?", open_file: "calc/ops.py", files: attempt["files"] }, as: :json

    expect(response).to have_http_status(:ok)
    expect(json).to include("reply" => "Line 2 subtracts.", "edits" => [])
    prompt = client.calls.first.map { |m| m[:content] }.join("\n")
    expect(prompt).to include("return a - b")
    expect(prompt).not_to include("from calc.ops import add\n\n\ndef test_add") # other files stay hidden
    expect(prompt).not_to include("SECRET-ROOT-CAUSE")

    saved = PrepAttempt.find(attempt["id"])
    expect(saved.transcript.map { |m| m["role"] }).to eq(%w[user assistant])
    expect(saved.responses.dig("files", "calc/ops.py")).to include("a - b")
  end

  it "applies the editing assistant's file rewrites to the saved working copy" do
    attempt = start("edit")
    client = FakePrepClient.new({ "reply" => "Fixed add.", "edits" => [ { "path" => "calc/ops.py", "content" => fixed_ops }, { "path" => "../x", "content" => "no" } ] })
    allow(OpenrouterClient).to receive(:new).and_return(client)

    post "/api/prep/attempts/#{attempt['id']}/assistant",
         params: { message: "Fix add", open_file: "tests/test_ops.py", files: attempt["files"] }, as: :json

    expect(json["edits"]).to eq([ { "path" => "calc/ops.py", "content" => fixed_ops } ])
    expect(json.dig("files", "calc/ops.py")).to eq(fixed_ops)
    expect(client.calls.first.last[:content]).to include("### tests/test_ops.py")
    expect(PrepAttempt.find(attempt["id"]).transcript.last["edits"]).to eq([ "calc/ops.py" ])
  end

  it "reports a missing key as 503 without storing the message" do
    attempt = start
    allow(OpenrouterClient).to receive(:new).and_raise(OpenrouterClient::MissingApiKeyError)

    post "/api/prep/attempts/#{attempt['id']}/assistant", params: { message: "hi", open_file: "calc/ops.py" }, as: :json

    expect(response).to have_http_status(:service_unavailable)
    expect(PrepAttempt.find(attempt["id"]).transcript).to eq([])
  end

  it "freezes on submit, releases hidden tests, then scores the reported run and queues the review" do
    attempt = start
    post "/api/prep/attempts/#{attempt['id']}/submit", params: { attempt: { responses: { files: { "calc/__init__.py" => "", "calc/ops.py" => fixed_ops, "tests/test_ops.py" => attempt["files"]["tests/test_ops.py"] }, test_runs: 3 } } }, as: :json

    graded = json["attempt"]
    expect(graded["status"]).to eq("grading")
    expect(graded["hidden_tests"].keys).to eq([ "test_hidden_ops.py" ])
    expect(response.body).not_to include("SECRET-ROOT-CAUSE")

    patch "/api/prep/attempts/#{attempt['id']}", params: { attempt: { responses: { files: { "calc/ops.py" => "x" } } } }, as: :json
    expect(response).to have_http_status(:conflict)

    expect {
      post "/api/prep/attempts/#{attempt['id']}/grade", params: { attempt: { results: hidden_results(b1: true, b2: false) } }, as: :json
    }.to have_enqueued_job(ReviewRepoTaskJob)

    result = json.dig("attempt", "result")
    expect(json.dig("attempt", "status")).to eq("completed")
    expect(result["score"]).to eq(50.0)
    expect(result.dig("verdict", "band")).to eq("at_risk")
    expect(result["behaviours"].first).to include("solved" => true, "root_cause" => "SECRET-ROOT-CAUSE add uses minus")
    expect(result["your_changes"].first["diff"]).to include("-    return a - b", "+    return a + b")
    expect(result["reference_changes"].first["path"]).to eq("calc/ops.py")
    expect(result["review"]).to eq("status" => "pending")

    post "/api/prep/attempts/#{attempt['id']}/grade", params: { attempt: { results: hidden_results(b1: true, b2: true) } }, as: :json
    expect(response).to have_http_status(:conflict)

    get "/api/prep/attempts/#{attempt['id']}/report"
    expect(json["report"]).to include("# AI-assisted repository task", "Root cause: SECRET-ROOT-CAUSE", "## Reference fix")
  end

  it "will not grade an attempt that was never submitted" do
    attempt = start
    post "/api/prep/attempts/#{attempt['id']}/grade", params: { attempt: { results: hidden_results(b1: true, b2: true) } }, as: :json
    expect(response).to have_http_status(:conflict)
  end
end
