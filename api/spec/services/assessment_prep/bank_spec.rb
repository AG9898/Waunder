require "rails_helper"

# Guards the real question banks in config/assessment_prep/. A malformed edit there would
# otherwise surface as a 500 halfway through a timed practice run.
RSpec.describe AssessmentPrep::Bank do
  before { described_class.reset! }

  let(:principle_keys) { described_class.principles.keys }

  it "keys all 16 principles with coaching text" do
    expect(principle_keys.size).to eq(16)
    expect(described_class.principles.values).to all(include("name", "summary", "coaching"))
  end

  it "keeps the coding step's plan, topics and resources as plain strings" do
    coding = described_class.coding
    expect(coding["plan"]).to all(be_a(String))
    expect(coding["topics"].flat_map(&:values)).to all(be_a(String))
    expect(coding["resources"].flat_map(&:values)).to all(be_a(String))
    expect(coding["resources"].map { |r| r["url"] }).to all(start_with("https://"))
  end

  describe "Blind 75 checklist" do
    let(:categories) { described_class.blind75.fetch("categories") }
    let(:problems) { categories.flat_map { |category| category["problems"] } }

    it "lists the 75 problems once each, in NeetCode's category order" do
      expect(categories.map { |c| c["name"] }).to eq(
        [ "Arrays & Hashing", "Two Pointers", "Sliding Window", "Stack", "Binary Search", "Linked List",
          "Trees", "Tries", "Heap / Priority Queue", "Backtracking", "Graphs", "Advanced Graphs",
          "1-D DP", "2-D DP", "Greedy", "Intervals", "Math & Geometry", "Bit Manipulation" ]
      )
      expect(problems.size).to eq(75)
      expect(problems.map { |p| p["slug"] }.uniq.size).to eq(75)
      expect(described_class.blind75_problems.keys).to include(
        "best-time-to-buy-and-sell-stock", "two-sum", "valid-anagram", "contains-duplicate", "group-anagrams"
      )
    end

    it "gives every problem the required keys, a known difficulty and well-formed links" do
      problems.each do |problem|
        expect(problem.values_at("slug", "title", "difficulty", "leetcode_url")).to all(be_a(String).and(be_present)), problem["slug"]
        expect(problem["slug"]).to match(/\A[a-z0-9]+(-[a-z0-9]+)*\z/)
        expect(%w[easy medium hard]).to include(problem["difficulty"])
        expect(problem["leetcode_url"]).to eq("https://leetcode.com/problems/#{problem['slug']}/")
        expect(problem["neetcode_url"]).to match(%r{\Ahttps://neetcode\.io/problems/[a-z0-9-]+\z}) if problem.key?("neetcode_url")
        expect(problem.keys - %w[slug title difficulty leetcode_url neetcode_url checks]).to be_empty, "#{problem['slug']} carries no hints or solutions"
      end
      expect(described_class.blind75_problems.values.map { |p| p["category"] }.uniq).to eq(categories.map { |c| c["name"] })
    end

    it "gives every problem default checks: expressions a judge would evaluate, no solution among them" do
      problems.each do |problem|
        checks = problem["checks"]
        expect(checks).to be_an(Array), problem["slug"]
        expect(checks.size).to be >= 2, "#{problem['slug']} needs at least two checks"
        expect(checks).to all(be_a(String).and(be_present)), problem["slug"]
        checks.each do |check|
          # One expression per line, so the runner can time each separately.
          expect(check).not_to include("\n"), "#{problem['slug']}: #{check}"
          # A check calls the answer rather than being it. Ruby cannot compile Python, so the
          # real guarantee — that each line is an *expression*, which no statement can be — is
          # `npm run check:problem-checks`, which compiles each one in Pyodide.
          expect(check).to include("("), "#{problem['slug']}: #{check} calls nothing"
        end
      end
    end
  end

  describe "repository tasks" do
    let(:tasks) { described_class.repo_tasks }

    it "ships six scenarios, each with a prompt, behaviours and the three file trees" do
      expect(tasks.size).to eq(6)
      tasks.each do |slug, task|
        expect(task).to include("slug" => slug, "time_limit_seconds" => 3600)
        expect(task.values_at("title", "summary", "prompt")).to all(be_present)
        expect(%w[easy medium hard]).to include(task["difficulty"])
        expect(task["behaviours"]).to all(include("id", "kind", "title", "symptom", "root_cause", "fix_notes"))
        expect(task["starter"]).to be_present
        expect(task["hidden"].keys).to all(match(/\Atest_hidden_\w+\.py\z/))
        expect(task["reference"].keys - task["starter"].keys).to be_empty
        expect(AssessmentPrep::RepoTask::Files.normalize(task["starter"])).to eq(task["starter"])
      end
    end

    it "keeps hidden-test file names unique across the flat grading directory" do
      tasks.each_value { |task| expect(task["hidden"].keys.map { |p| File.basename(p) }.uniq.size).to eq(task["hidden"].size) }
    end
  end

  describe "work simulation bank" do
    let(:items) { described_class.simulation.fetch("items") }

    it "has unique ids, known principles and a well-formed key per type" do
      expect(items.map { |i| i["id"] }).to eq(items.map { |i| i["id"] }.uniq)

      items.each do |item|
        expect(item["principles"] - principle_keys).to be_empty, "#{item['id']} principles"
        %w[prompt context explanation takeaway subject from].each do |field|
          expect(item[field]).to be_present, "#{item['id']} #{field}"
        end
        keys = item["options"].map { |o| o["key"] }
        expect(item["options"]).to all(include("id", "text", "rationale"))

        case item["type"]
        when "rate" then expect(keys).to all(be_between(1, 4))
        when "mostleast"
          expect(keys.count(keys.max)).to eq(1), "#{item['id']} unique most"
          expect(keys.count(keys.min)).to eq(1), "#{item['id']} unique least"
        when "choice"
          expect(keys.count(1)).to eq(1), "#{item['id']} one best answer"
          expect(keys - [ 1, 0.25, 0 ]).to be_empty
        when "rank" then expect(keys.sort).to eq((1..keys.size).to_a)
        else raise "unknown type #{item['type']}"
        end
      end
    end

    it "fills every per-type quota" do
      counts = items.map { |i| i["type"] }.tally
      AssessmentPrep::Sampler::SIMULATION_QUOTAS.each { |type, quota| expect(counts[type]).to be >= quota }
    end
  end

  describe "work style bank" do
    let(:items) { described_class.style.fetch("items") }

    it "has well-formed pair and likert items in known sections" do
      sections = described_class.style_sections.map { |s| s["id"] }
      expect(items.map { |i| i["id"] }).to eq(items.map { |i| i["id"] }.uniq)

      items.each do |item|
        expect(sections).to include(item["section"])
        expect(item["principles"] - principle_keys).to be_empty, "#{item['id']} principles"
        expect(item["note"]).to be_present
        if item["type"] == "pair"
          expect(item.values_at("a", "b")).to all(be_present)
          expect(%w[a b none]).to include(item["aligned"])
        else
          expect(item["text"]).to be_present
          expect(%w[positive negative]).to include(item["direction"])
        end
      end
    end

    it "keeps every consistency group's alignment and the section sizes sampleable" do
      described_class.style_sections.each do |section|
        expect(items.count { |i| i["section"] == section["id"] }).to be >= section["item_count"]
      end
      items.group_by { |i| i["consistency_group"] }.except(nil).each_value do |group|
        expect(group.size).to be >= 2
        expect(group).to all(satisfy { |i| i["aligned"] != "none" && !i["impression"] })
      end
    end
  end

  describe "attempt pipeline over the real banks" do
    let(:answer_fields) { %i[key rationale explanation takeaway aligned direction note impression consistency_group] }

    def random_response(item, rng)
      case item[:type]
      when "rate" then item[:options].to_h { |o| [ o[:id], rng.rand(1..4) ] }
      when "mostleast" then item[:options].map { |o| o[:id] }.sample(2, random: rng).then { |m, l| { "most" => m, "least" => l } }
      when "choice" then item[:options].sample(random: rng)[:id]
      when "rank" then item[:options].map { |o| o[:id] }.shuffle(random: rng)
      when "pair" then rng.rand(1..4)
      when "likert" then rng.rand(1..5)
      end
    end

    it "samples, presents without keys, and scores for many seeds", :aggregate_failures do
      %w[work_simulation work_style].each do |kind|
        25.times do |seed|
          rng = Random.new(seed)
          layout = AssessmentPrep::Sampler.new(kind: kind, seed: seed).layout
          expected = kind == "work_simulation" ? 18 : described_class.style_sections.sum { |s| s["item_count"] }
          expect(layout.size).to eq(expected)
          expect(layout.map { |e| e["item_id"] }.uniq.size).to eq(expected)

          attempt = PrepAttempt.new(kind: kind, seed: seed, layout: layout, started_at: 5.minutes.ago,
                                    time_limit_seconds: kind == "work_simulation" ? 2700 : nil)
          presented = layout.map { |e| AssessmentPrep::Presenter.present_item(kind, e) }
          presented.each { |item| expect(item.keys & answer_fields).to be_empty }

          raw = presented.to_h { |item| [ item[:id], random_response(item, rng) ] }
          attempt.responses = AssessmentPrep::Responses.normalize(kind, layout, raw.deep_stringify_keys)
          scorer = kind == "work_simulation" ? AssessmentPrep::SimulationScorer : AssessmentPrep::StyleScorer
          result = scorer.new(attempt).call

          expect(result["score"]).to be_between(0, 100)
          expect(result["items"].size).to eq(expected)
          attempt.assign_attributes(status: "completed", result: result, completed_at: Time.current, duration_seconds: 300)
          expect(AssessmentPrep::Report.new(attempt).to_markdown).to include("## What to improve")
        end
      end
    end
  end
end
