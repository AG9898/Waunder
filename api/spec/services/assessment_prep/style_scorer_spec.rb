require "rails_helper"

RSpec.describe AssessmentPrep::StyleScorer do
  around do |example|
    AssessmentPrep::Bank.use_dir(Rails.root.join("spec/fixtures/assessment_prep"))
    example.run
  ensure
    AssessmentPrep::Bank.use_dir(nil)
  end

  def layout(flip: false)
    [
      { "item_id" => "p1", "section" => "sde", "flip" => flip },
      { "item_id" => "l1", "section" => "sde" },
      { "item_id" => "imp", "section" => "sde" },
      { "item_id" => "fill", "section" => "sde", "flip" => false },
      { "item_id" => "g1", "section" => "general" },
      { "item_id" => "g2", "section" => "general", "flip" => false }
    ]
  end

  def score(responses, flip: false)
    described_class.new(PrepAttempt.new(kind: "work_style", seed: 1, layout: layout(flip: flip),
                                        responses: responses, started_at: Time.current)).call
  end

  def item(result, id)
    result["items"].find { |i| i["id"] == id }
  end

  let(:aligned) { { "p1" => 1, "l1" => 1, "imp" => 2, "fill" => 2, "g1" => 5, "g2" => 4 } }

  it "gives fully aligned, consistent, honest answers 100% and a strong fit" do
    result = score(aligned)

    expect(result["score"]).to eq(100.0)
    expect(result.dig("verdict", "band")).to eq("strong")
    expect(item(result, "fill")["outcome"]).to eq("unscored")
  end

  it "reads a pair through the displayed A/B swap" do
    # With the sides swapped, the aligned statement is on the right (position 4).
    result = score(aligned.merge("p1" => 4), flip: true)

    expect(item(result, "p1")["alignment"]).to eq(1.0)
    expect(item(result, "p1")["aligned_label"]).to eq("Strongly B")
  end

  it "only gives full credit at the strong end of the scale" do
    result = score(aligned.merge("g1" => 4, "g2" => 3))

    expect(item(result, "g1")["alignment"]).to eq(0.6)
    expect(item(result, "g2")["alignment"]).to eq(0.6)
  end

  it "flags contradictions inside a consistency group" do
    result = score(aligned.merge("l1" => 5))

    expect(result["contradictions"].first).to include("group" => "speed")
    expect(result["red_flags"]).not_to be_empty
  end

  it "flags strong agreement with a faking-good probe and withholds the strong verdict" do
    result = score(aligned.merge("imp" => 5))

    expect(result["impression_score"]).to eq(1.0)
    expect(item(result, "imp")["outcome"]).to eq("flagged")
    expect(result.dig("verdict", "band")).not_to eq("strong")
  end
end
