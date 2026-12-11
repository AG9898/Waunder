require "rails_helper"

RSpec.describe "AssessmentPrep::RepoTask" do
  around do |example|
    AssessmentPrep::Bank.use_dir(Rails.root.join("spec/fixtures/assessment_prep"))
    example.run
  ensure
    AssessmentPrep::Bank.use_dir(nil)
  end

  let(:task) { AssessmentPrep::Bank.repo_task("fx-calc") }

  def attempt(files: task["starter"], test_runs: 1, started_at: 10.minutes.ago)
    PrepAttempt.create!(kind: "repo_task", seed: 1, layout: [ { "scenario" => "fx-calc", "assistant_mode" => "edit" } ],
                        responses: { "files" => files, "test_runs" => test_runs }, time_limit_seconds: 3600, started_at: started_at)
  end

  def run(**outcomes)
    { "visible" => [ { "nodeid" => "tests/test_ops.py::test_add", "outcome" => outcomes.fetch(:visible, "passed") } ],
      "hidden" => %w[test_b1_add test_b1_add_negative test_b2_mul test_regression_mul_zero].map do |name|
        { "nodeid" => "_hidden/test_hidden_ops.py::#{name}", "outcome" => outcomes.fetch(name.to_sym, "passed") }
      end }
  end

  describe AssessmentPrep::RepoTask::Scorer do
    def score(results, record: attempt, submitted_at: Time.current)
      described_class.new(record, task: task, results: results, submitted_at: submitted_at).call
    end

    it "gives full marks and a pass only when every hidden test passes" do
      result = score(run)
      expect(result).to include("score" => 100.0, "solved" => 2, "total" => 2)
      expect(result.dig("verdict", "band")).to eq("strong")
      expect(result["red_flags"]).to eq([])
    end

    it "credits a partly fixed behaviour but does not count it solved" do
      result = score(run(test_b1_add_negative: "failed"))
      expect(result["score"]).to eq(75.0)
      expect(result["behaviours"].first).to include("solved" => false, "credit" => 0.5)
      expect(result.dig("verdict", "band")).to eq("borderline")
    end

    it "takes ten points per broken regression and flags it" do
      result = score(run(test_regression_mul_zero: "failed"))
      expect(result["score"]).to eq(90.0)
      expect(result.dig("verdict", "band")).to eq("borderline")
      expect(result["red_flags"].first["message"]).to include("test_regression_mul_zero")
    end

    it "scores zero when the hidden suite cannot be collected" do
      results = { "visible" => [], "hidden" => [ { "nodeid" => "_hidden/test_hidden_ops.py", "outcome" => "error" } ] }
      result = score(results)
      expect(result).to include("score" => 0.0, "collection_error" => true)
      expect(result.dig("verdict", "band")).to eq("at_risk")
    end

    it "drops a band for overtime and flags untested, failing submissions" do
      record = attempt(test_runs: 0, started_at: 2.hours.ago)
      result = score(run(visible: "failed"), record: record)
      expect(result.dig("verdict", "band")).to eq("borderline")
      expect(result["red_flags"].map { |f| f["message"] }.join).to include("never ran the tests", "visible test still failing", "60-minute limit")
    end
  end

  describe AssessmentPrep::RepoTask::LineDiff do
    it "reports changed files as unified hunks" do
      changes = described_class.files({ "a.py" => "one\ntwo\nthree\n", "same.py" => "x" }, { "a.py" => "one\n2\nthree\n", "same.py" => "x", "new.py" => "n" })
      expect(changes.map { |c| [ c["path"], c["status"] ] }).to eq([ [ "a.py", "modified" ], [ "new.py", "added" ] ])
      expect(changes.first["diff"]).to eq("@@ -1 +1 @@\n one\n-two\n+2\n three")
    end
  end

  describe AssessmentPrep::RepoTask::Files do
    it "keeps workspace text files and drops escapes, hidden-dir writes and non-strings" do
      files = described_class.normalize({ "a/b.py" => "x", "../c.py" => "x", "/abs.py" => "x", "_hidden/t.py" => "x", "d.py" => 3 })
      expect(files).to eq("a/b.py" => "x")
      expect(described_class.normalize("nope")).to be_nil
    end
  end

  describe AssessmentPrep::RepoTask::Reviewer do
    let(:record) do
      r = attempt
      result = AssessmentPrep::RepoTask::Scorer.new(r, task: task, results: run, submitted_at: Time.current).call
      r.update!(status: "completed", result: result, score: result["score"], completed_at: Time.current, duration_seconds: 600)
      r
    end

    it "turns the model's JSON into a stored review" do
      client = Struct.new(:model) do
        def complete_json(_messages, temperature:)
          { "summary" => "Solid.", "behaviours" => [ { "id" => "b1", "assessment" => "Right fix." } ], "process" => "Tested.",
            "ai_collaboration" => { "rating" => 9, "went_well" => [ "context" ], "improve" => [] }, "code_quality" => "Minimal.", "next_time" => [ "Keep going." ] }
        end
      end.new("fake/model")

      review = described_class.new(record, client: client).call
      expect(review).to include("status" => "ready", "summary" => "Solid.", "model" => "fake/model")
      expect(review.dig("ai_collaboration", "rating")).to eq(5)
    end

    it "marks the review skipped when no key is configured" do
      allow(OpenrouterClient).to receive(:new).and_raise(OpenrouterClient::MissingApiKeyError)
      expect(described_class.new(record).call["status"]).to eq("skipped")
    end
  end
end
