require "rails_helper"

RSpec.describe AssessmentPrep::Problems do
  before { AssessmentPrep::Bank.reset! }

  describe ".payload" do
    it "merges saved rows into the 75 config problems and lists custom problems newest first" do
      PrepProblemNote.create!(problem_slug: "two-sum", status: "solved", notes: "hash map", solution: "pass")
      older = PrepProblemNote.create!(source: "custom", problem_slug: "older", title: "Older", created_at: 2.days.ago)
      PrepProblemNote.create!(source: "custom", problem_slug: "newer", title: "Newer", status: "attempted")

      data = described_class.payload
      two_sum = data["categories"].first["problems"].find { |p| p["slug"] == "two-sum" }

      expect(two_sum).to include("status" => "solved", "notes" => "hash map", "solution" => "pass", "category" => "Arrays & Hashing")
      expect(data["categories"].first["problems"].first).to include("slug" => "contains-duplicate", "status" => "not_started", "updated_at" => nil)
      expect(data["custom"].map { |p| p["slug"] }).to eq([ "newer", older.problem_slug ])
      expect(data["summary"]).to eq(
        "total" => 77,
        "by_status" => { "not_started" => 75, "attempted" => 1, "solved" => 1, "review" => 0 },
        "blind75" => { "total" => 75, "by_status" => { "not_started" => 74, "attempted" => 0, "solved" => 1, "review" => 0 } }
      )
    end
  end

  describe ".to_markdown" do
    it "exports only touched problems, with solutions in a python fence that survives backticks" do
      PrepProblemNote.create!(problem_slug: "two-sum", status: "solved", notes: "Use a dict.", solution: "x = '```'\n")
      PrepProblemNote.create!(problem_slug: "valid-anagram", status: "not_started")
      PrepProblemNote.create!(source: "custom", problem_slug: "koko", title: "Koko", category: "Binary Search", status: "attempted")

      md = described_class.to_markdown

      expect(md).to include("Blind 75: 1/75 solved.", "## Arrays & Hashing", "### Two Sum (easy, solved)", "Use a dict.",
                            "````python\nx = '```'\n````", "## My other problems", "### Koko (attempted)", "Category: Binary Search")
      expect(md).not_to include("Valid Anagram")
    end

    it "says so when nothing has been touched" do
      expect(described_class.to_markdown).to include("No problems touched yet.")
    end
  end

  describe ".import!" do
    let(:data) do
      {
        "version" => 1,
        "problems" => [
          { "slug" => "two-sum", "status" => "solved", "notes" => "n", "solution" => "s" },
          { "slug" => "group-anagrams", "status" => "attempted" },
          { "source" => "custom", "title" => "Koko Eating Bananas", "difficulty" => "medium", "status" => "review" }
        ]
      }
    end

    it "upserts and is idempotent" do
      expect(described_class.import!(data)).to eq("created" => 3, "updated" => 0, "unchanged" => 0)
      expect(described_class.import!(data)).to eq("created" => 0, "updated" => 0, "unchanged" => 3)
      expect(PrepProblemNote.find_by(problem_slug: "koko-eating-bananas")).to have_attributes(source: "custom", difficulty: "medium", status: "review")

      data["problems"][1]["status"] = "solved"
      expect(described_class.import!(data)).to eq("created" => 0, "updated" => 1, "unchanged" => 2)
      expect(PrepProblemNote.count).to eq(3)
    end

    it "rolls the whole file back on one bad item" do
      data["problems"] << { "slug" => "not-a-problem", "status" => "solved" }
      expect { described_class.import!(data) }.to raise_error(described_class::ImportError, /unknown Blind 75 slug/)
      expect(PrepProblemNote.count).to eq(0)

      expect { described_class.import!("version" => 2, "problems" => []) }.to raise_error(described_class::ImportError, /version/)
      expect { described_class.import!("version" => 1, "problems" => [ { "slug" => "two-sum", "status" => "done" } ]) }
        .to raise_error(described_class::ImportError, /Status/)
      expect { described_class.import!("version" => 1, "problems" => [ { "source" => "custom" } ]) }
        .to raise_error(described_class::ImportError, /needs a title/)
    end
  end
end
