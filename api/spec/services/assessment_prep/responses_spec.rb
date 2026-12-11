require "rails_helper"

RSpec.describe AssessmentPrep::Responses do
  around do |example|
    AssessmentPrep::Bank.use_dir(Rails.root.join("spec/fixtures/assessment_prep"))
    example.run
  ensure
    AssessmentPrep::Bank.use_dir(nil)
  end

  let(:layout) { %w[fx-rate fx-ml fx-choice fx-rank].map { |id| { "item_id" => id } } }

  it "keeps well-formed answers and drops everything else" do
    raw = {
      "fx-rate" => { "a" => 4, "b" => "3", "z" => 4, "c" => 9 },
      "fx-ml" => { "most" => "a", "least" => "a" },
      "fx-choice" => "b",
      "fx-rank" => %w[a b c],
      "not-in-layout" => "a"
    }

    expect(described_class.normalize("work_simulation", layout, raw)).to eq(
      "fx-rate" => { "a" => 4, "b" => 3 },
      "fx-choice" => "b"
    )
  end

  it "accepts survey scale positions only in range" do
    style_layout = [ { "item_id" => "p1" }, { "item_id" => "g1" } ]

    expect(described_class.normalize("work_style", style_layout, { "p1" => 5, "g1" => 5 })).to eq("g1" => 5)
  end
end
