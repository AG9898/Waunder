require "rails_helper"

RSpec.describe AssessmentPrep::SolutionAnalyzer do
  # A stand-in for OpenrouterClient: the HTTP seam is covered by that client's own spec, so
  # these examples are about the prompt we send and what we accept back.
  class FakeAnalyzerClient
    attr_reader :calls

    def initialize(payload)
      @payload = payload
      @calls = []
    end

    def complete_json(messages)
      @calls << messages
      raise @payload if @payload.is_a?(StandardError)

      @payload
    end
  end

  def row(solution: "class Solution:\n    pass\n", **attrs)
    PrepProblemNote.create!(problem_slug: "two-sum", source: "blind75", solution: solution, **attrs)
  end

  let(:payload) do
    {
      "time_complexity" => "O(n)",
      "space_complexity" => "O(n)",
      "time_reasoning" => "One pass over nums.",
      "space_reasoning" => "A dict of every value seen.",
      "approach" => "hash map of value to index",
      "concerns" => [ "Assumes exactly one answer exists." ]
    }
  end

  describe ".call" do
    it "caches the analysis on the row and reports it" do
      note = row
      client = FakeAnalyzerClient.new(payload)

      result = described_class.call(note, client: client)

      expect(result).to be_analyzed
      expect(note.reload.analysis).to include(
        "time_complexity" => "O(n)",
        "space_complexity" => "O(n)",
        "approach" => "hash map of value to index",
        "concerns" => [ "Assumes exactly one answer exists." ]
      )
      expect(note.analysis["analyzed_at"]).to be_present
    end

    it "sends the problem's title and the solution, and asks for JSON only" do
      client = FakeAnalyzerClient.new(payload)

      described_class.call(row, client: client)

      system, user = client.calls.sole
      expect(system[:content]).to include("time_complexity", "space_complexity", "concerns")
      expect(system[:content]).to include("Do not claim the solution is correct")
      expect(user[:content]).to include("Problem: Two Sum", "class Solution:")
    end

    it "keeps only the keys the screen renders, as the types it expects" do
      client = FakeAnalyzerClient.new(
        "time_complexity" => "O(n)",
        "space_complexity" => { "nested" => "object" },
        "concerns" => "not an array",
        "extra_key" => "dropped"
      )

      described_class.call(note = row, client: client)

      analysis = note.reload.analysis
      expect(analysis).not_to have_key("extra_key")
      expect(analysis["space_complexity"]).to eq("")
      expect(analysis["concerns"]).to eq([ "not an array" ])
      expect(analysis["time_reasoning"]).to eq("")
    end

    it "skips rather than raising when there is nothing to analyse" do
      result = described_class.call(row(solution: "   "), client: FakeAnalyzerClient.new(payload))

      expect(result).to be_skipped
      expect(result.detail).to eq("no_solution")
    end

    it "skips a paste far longer than any solution" do
      note = row(solution: "x = 1\n" * 10_000)
      result = described_class.call(note, client: FakeAnalyzerClient.new(payload))

      expect(result).to be_skipped
      expect(result.detail).to eq("too_long")
    end

    it "skips with no API key configured, leaving the row untouched" do
      note = row
      allow(OpenrouterClient).to receive(:new).and_raise(OpenrouterClient::MissingApiKeyError)

      result = described_class.call(note)

      expect(result).to be_skipped
      expect(result.detail).to eq("no_api_key")
      expect(note.reload.analysis).to be_nil
    end

    it "reports an LLM failure without raising or caching anything" do
      note = row
      client = FakeAnalyzerClient.new(OpenrouterClient::RequestError.new("429"))

      result = described_class.call(note, client: client)

      expect(result).to be_failed
      expect(note.reload.analysis).to be_nil
    end
  end

  describe ".stale?" do
    it "is true once the solution has moved on from what was analysed" do
      note = row
      described_class.call(note, client: FakeAnalyzerClient.new(payload))
      expect(described_class.stale?(note.reload)).to be(false)

      note.update!(solution: "class Solution:\n    return 1\n")
      expect(described_class.stale?(note)).to be(true)
    end

    it "ignores whitespace either side, which is not a change to the code" do
      note = row(solution: "x = 1")
      described_class.call(note, client: FakeAnalyzerClient.new(payload))

      note.update!(solution: "  x = 1\n\n")
      expect(described_class.stale?(note.reload)).to be(false)
    end

    it "is false for a row that has never been analysed" do
      expect(described_class.stale?(row)).to be(false)
    end
  end
end
