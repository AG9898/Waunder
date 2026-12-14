require "rails_helper"

RSpec.describe PrepProblemNote do
  it "accepts a Blind 75 slug and rejects one the bank does not list" do
    expect(described_class.new(problem_slug: "two-sum")).to be_valid
    row = described_class.new(problem_slug: "not-a-real-problem")
    expect(row).not_to be_valid
    expect(row.errors[:problem_slug]).to include("is not a Blind 75 problem")
  end

  it "requires a title for a custom problem and validates its optional fields" do
    expect(described_class.new(source: "custom", problem_slug: "koko")).not_to be_valid
    expect(described_class.new(source: "custom", problem_slug: "koko", title: "Koko", difficulty: "Medium", url: " ")).to be_valid
    expect(described_class.new(source: "custom", problem_slug: "koko", title: "Koko", difficulty: "extreme")).not_to be_valid
    expect(described_class.new(source: "custom", problem_slug: "koko", title: "Koko", url: "javascript:alert(1)")).not_to be_valid
  end

  it "rejects an unknown status, and notes or a solution over 100 KB" do
    expect(described_class.new(problem_slug: "two-sum", status: "done")).not_to be_valid
    expect(described_class.new(problem_slug: "two-sum", notes: "a" * (100.kilobytes + 1))).not_to be_valid
    expect(described_class.new(problem_slug: "two-sum", solution: "a" * 100.kilobytes)).to be_valid
  end

  it "backs the status and source rules with check constraints" do
    row = described_class.create!(problem_slug: "two-sum")
    expect { row.update_columns(status: "done") }.to raise_error(ActiveRecord::StatementInvalid)
  end

  it "builds custom slugs that never collide with the bank or another row" do
    expect(described_class.unique_custom_slug("Koko Eating Bananas!")).to eq("koko-eating-bananas")
    expect(described_class.unique_custom_slug("Two Sum")).to eq("two-sum-2")
    described_class.create!(source: "custom", problem_slug: "koko-eating-bananas", title: "Koko")
    expect(described_class.unique_custom_slug("Koko eating bananas")).to eq("koko-eating-bananas-2")
    expect(described_class.unique_custom_slug("!!!")).to eq("problem")
    expect(described_class.unique_custom_slug("New")).to eq("new-2")
  end
end
