require "rails_helper"

RSpec.describe "Api assessment prep", type: :request do
  PREP_AUTH_ENV = {
    "APP_SHARED_SECRET" => "correct-passphrase",
    "SESSION_SECRET" => "session-signing-secret"
  }.freeze

  around do |example|
    original_env = PREP_AUTH_ENV.keys.to_h { |key| [ key, ENV[key] ] }
    PREP_AUTH_ENV.each { |key, value| ENV[key] = value }
    AssessmentPrep::Bank.use_dir(Rails.root.join("spec/fixtures/assessment_prep"))
    example.run
  ensure
    AssessmentPrep::Bank.use_dir(nil)
    original_env.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
  end

  def sign_in!
    post "/api/session", params: { passphrase: "correct-passphrase" }
    expect(response).to have_http_status(:ok)
  end

  def json
    JSON.parse(response.body)
  end

  def start(kind)
    post "/api/prep/attempts", params: { attempt: { kind: kind } }, as: :json
    expect(response).to have_http_status(:created)
    json["attempt"]
  end

  # Every field that would reveal an answer before submit.
  PREP_ANSWER_FIELDS = %w[key rationale explanation takeaway principles aligned direction note impression consistency_group result].freeze

  def leaked_fields(node)
    case node
    when Hash then node.flat_map { |k, v| (PREP_ANSWER_FIELDS.include?(k) ? [ k ] : []) + leaked_fields(v) }
    when Array then node.flat_map { |v| leaked_fields(v) }
    else []
    end
  end

  it "requires owner authentication" do
    get "/api/prep"
    expect(response).to have_http_status(:unauthorized)

    post "/api/prep/attempts", params: { attempt: { kind: "work_style" } }, as: :json
    expect(response).to have_http_status(:unauthorized)
  end

  it "serves the three-step overview with attempt history" do
    sign_in!
    start("work_style")

    get "/api/prep"

    prep = json["prep"]
    expect(prep.dig("coding", "resources")).not_to be_empty
    expect(prep["sections"].map { |s| s["kind"] }).to eq(%w[work_simulation work_style repo_task])
    expect(prep["attempts"].first).to include("kind" => "work_style", "status" => "in_progress")
  end

  it "starts a timed simulation without exposing any answer field" do
    sign_in!
    attempt = start("work_simulation")

    expect(attempt["time_limit_seconds"]).to eq(2700)
    expect(attempt["items"].size).to eq(4)
    expect(attempt["items"].first["options"].first.keys).to contain_exactly("id", "text")
    expect(leaked_fields(attempt)).to be_empty

    get "/api/prep/attempts/#{attempt['id']}"
    expect(leaked_fields(json["attempt"])).to be_empty
  end

  it "rejects an unknown kind" do
    sign_in!
    post "/api/prep/attempts", params: { attempt: { kind: "coding" } }, as: :json

    expect(response).to have_http_status(:unprocessable_content)
  end

  it "autosaves, submits once, then serves the frozen review and a Markdown report" do
    sign_in!
    attempt = start("work_style")
    id = attempt["id"]

    patch "/api/prep/attempts/#{id}", params: { attempt: { responses: { "g1" => 5, "bogus" => 1 } } }, as: :json
    expect(response).to have_http_status(:ok)
    expect(PrepAttempt.find(id).responses).to eq("g1" => 5)

    answers = attempt["items"].to_h { |i| [ i["id"], i["type"] == "likert" ? 4 : 2 ] }
    post "/api/prep/attempts/#{id}/submit", params: { attempt: { responses: answers } }, as: :json
    expect(response).to have_http_status(:ok)

    done = json["attempt"]
    expect(done["status"]).to eq("completed")
    expect(done["result"]["items"].size).to eq(attempt["items"].size)
    expect(done["result"]["verdict"]).to include("band", "label")
    expect(done["score"]).to be_a(Numeric)

    post "/api/prep/attempts/#{id}/submit", params: { attempt: { responses: {} } }, as: :json
    expect(response).to have_http_status(:conflict)
    patch "/api/prep/attempts/#{id}", params: { attempt: { responses: {} } }, as: :json
    expect(response).to have_http_status(:conflict)

    get "/api/prep/attempts/#{id}/report"
    expect(response).to have_http_status(:ok)
    expect(json["report"]).to include("# Work Style Surveys: attempt #{id}", "## What to improve")
  end

  it "refuses a report before submit and 404s an unknown attempt" do
    sign_in!
    attempt = start("work_simulation")

    get "/api/prep/attempts/#{attempt['id']}/report"
    expect(response).to have_http_status(:conflict)

    get "/api/prep/attempts/0"
    expect(response).to have_http_status(:not_found)
  end
end
