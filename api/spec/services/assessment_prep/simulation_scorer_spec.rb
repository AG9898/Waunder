require "rails_helper"

RSpec.describe AssessmentPrep::SimulationScorer do
  around do |example|
    AssessmentPrep::Bank.use_dir(Rails.root.join("spec/fixtures/assessment_prep"))
    example.run
  ensure
    AssessmentPrep::Bank.use_dir(nil)
  end

  let(:layout) do
    %w[fx-rate fx-ml fx-choice fx-rank].map { |id| { "item_id" => id, "option_order" => %w[d c b a] } }
  end

  def attempt(responses, started_at: 10.minutes.ago)
    PrepAttempt.new(kind: "work_simulation", seed: 1, layout: layout, responses: responses,
                    time_limit_seconds: 2700, started_at: started_at)
  end

  def item(result, id)
    result["items"].find { |i| i["id"] == id }
  end

  let(:perfect) do
    {
      "fx-rate" => { "a" => 4, "b" => 3, "c" => 2, "d" => 1 },
      "fx-ml" => { "most" => "a", "least" => "d" },
      "fx-choice" => "a",
      "fx-rank" => %w[a b c d]
    }
  end

  it "gives a perfect run 100% and a strong verdict" do
    result = described_class.new(attempt(perfect)).call

    expect(result["score"]).to eq(100.0)
    expect(result.dig("verdict", "band")).to eq("strong")
    expect(result["red_flags"]).to be_empty
  end

  it "scores rate items harshly: off by one is 0.4 and an inverted extreme is flagged" do
    responses = perfect.merge("fx-rate" => { "a" => 3, "b" => 3, "c" => 2, "d" => 3 })
    rate = item(described_class.new(attempt(responses)).call, "fx-rate")

    # a: 0.4, b: 1, c: 1, d off by two: 0  => 2.4 / 4
    expect(rate["score"]).to eq(0.6)
    expect(rate["flags"].size).to eq(1)
  end

  it "zeroes an inverted most/least pick and flags it" do
    responses = perfect.merge("fx-ml" => { "most" => "d", "least" => "b" })
    result = described_class.new(attempt(responses)).call

    expect(item(result, "fx-ml")["score"]).to eq(0.0)
    expect(result["red_flags"].map { |f| f["item_id"] }).to include("fx-ml")
  end

  it "gives partial credit for the defensible choice and squares rank distance" do
    responses = perfect.merge("fx-choice" => "b", "fx-rank" => %w[b a c d])
    result = described_class.new(attempt(responses)).call

    expect(item(result, "fx-choice")["score"]).to eq(0.25)
    # footrule 2 of max 8 => (0.75)^2
    expect(item(result, "fx-rank")["score"]).to eq(0.563)
    expect(item(result, "fx-rank")["flags"]).not_to be_empty
  end

  it "scores unanswered items as zero and says so" do
    result = described_class.new(attempt(perfect.except("fx-rank"))).call

    expect(result["score"]).to eq(75.0)
    expect(item(result, "fx-rank")["outcome"]).to eq("unanswered")
    expect(result["improvements"].join).to include("unanswered")
  end

  it "drops a band when submitted past the time limit" do
    late = attempt(perfect, started_at: 50.minutes.ago)
    result = described_class.new(late, submitted_at: Time.current).call

    expect(result["overtime"]).to be(true)
    expect(result.dig("verdict", "band")).to eq("borderline")
  end

  it "freezes the review in display order with the keys and the owner's answers" do
    rate = item(described_class.new(attempt(perfect)).call, "fx-rate")

    expect(rate["options"].map { |o| o["id"] }).to eq(%w[d c b a])
    expect(rate["options"].first).to include("key" => 1, "your" => "Very ineffective", "rationale" => "r")
    expect(rate).to include("explanation" => "e", "takeaway" => "t", "principles" => [ "Customer Obsession" ])
  end
end
