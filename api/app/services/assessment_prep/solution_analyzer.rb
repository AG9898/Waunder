module AssessmentPrep
  # Reads one practice solution and reports its time and space complexity, the reasoning
  # behind them, and anything that looks wrong — the written half of what a judge shows after
  # a submission.
  #
  # ## Why this one is an LLM call
  #
  # The project prefers a deterministic script wherever the input shape is predictable, and
  # most of this feature is: whether the code runs, whether each check passes and how long it
  # took are all measured in the browser (web/src/lib/pyodide). Big-O over arbitrary Python is
  # not that — it needs reading the code, not running it — so this half goes to OpenRouter.
  #
  # ## It never decides whether the solution is correct
  #
  # Correctness comes from the owner's own checks, which actually execute. The model is asked
  # for *concerns* instead, and is told to say so plainly when it sees none. A model's "this
  # looks right" is not evidence, and presenting it as a verdict next to real test results
  # would make the weaker signal look like the stronger one.
  #
  # Guardrails, as for every other generator here:
  # - All LLM access goes through OpenrouterClient; no network access of its own.
  # - With no API key configured it skips gracefully rather than raising.
  # - Logs only the slug and status, never the solution or the completion.
  module SolutionAnalyzer
    STATUS_ANALYZED = "analyzed".freeze
    STATUS_SKIPPED = "skipped".freeze
    STATUS_FAILED = "failed".freeze
    # Enough for any Blind 75 answer; a paste far past this is not a solution to analyse.
    MAX_SOLUTION_CHARS = 20_000

    Result = Struct.new(:status, :analysis, :detail, keyword_init: true) do
      def analyzed? = status == STATUS_ANALYZED
      def skipped? = status == STATUS_SKIPPED
      def failed? = status == STATUS_FAILED
    end

    SYSTEM_PROMPT = <<~PROMPT.freeze
      You review one Python solution to a coding-interview problem and report its complexity.

      Reply with JSON only, with exactly these keys:
        "time_complexity": big-O in terms of the input, e.g. "O(n)" or "O(n log n)".
        "space_complexity": big-O of the extra space the solution uses, excluding the input.
        "time_reasoning": one or two sentences naming what in the code costs that much.
        "space_reasoning": one or two sentences naming what the extra space holds.
        "approach": one sentence naming the technique, e.g. "hash set of seen values".
        "concerns": an array of short strings for anything that looks wrong, unhandled or
        needlessly slow. Use [] when you see nothing worth raising.

      Rules:
      - Judge only the code you are given. Do not assume helper functions exist.
      - Name the variable the complexity is in terms of when it is not simply the input length.
      - Do not claim the solution is correct. If you believe it is wrong, say what input breaks
        it in "concerns".
      - No prose outside the JSON object.
    PROMPT

    module_function

    # Analyse `row`'s solution and cache the result on it. Returns a Result; the caller decides
    # what a skip or a failure means for its response.
    def call(row, client: nil)
      solution = row.solution.to_s.strip
      return Result.new(status: STATUS_SKIPPED, detail: "no_solution") if solution.empty?
      return Result.new(status: STATUS_SKIPPED, detail: "too_long") if solution.length > MAX_SOLUTION_CHARS

      llm = client || build_client
      return Result.new(status: STATUS_SKIPPED, detail: "no_api_key") if llm.nil?

      payload = llm.complete_json(messages(row, solution))
      analysis = normalize(payload, solution)
      row.update!(analysis: analysis)
      Rails.logger.info("SolutionAnalyzer analyzed slug=#{row.problem_slug}")
      Result.new(status: STATUS_ANALYZED, analysis: analysis)
    rescue OpenrouterClient::Error => e
      Rails.logger.warn("SolutionAnalyzer failed slug=#{row.problem_slug} error=#{e.class}")
      Result.new(status: STATUS_FAILED, detail: e.class.name)
    end

    def build_client
      OpenrouterClient.new
    rescue OpenrouterClient::MissingApiKeyError
      nil
    end

    def messages(row, solution)
      problem = Bank.blind75_problems[row.problem_slug]
      title = problem&.fetch("title", nil) || row.title.presence || row.problem_slug
      [
        { role: "system", content: SYSTEM_PROMPT },
        { role: "user", content: "Problem: #{title}\n\nSolution:\n```python\n#{solution}\n```" }
      ]
    end

    # Keep only the keys the screen renders, as the types it expects. A model that answers with
    # a number, a nested object or an extra key must not reach the client or the column.
    def normalize(payload, solution)
      payload = {} unless payload.is_a?(Hash)
      {
        "time_complexity" => text(payload["time_complexity"], 60),
        "space_complexity" => text(payload["space_complexity"], 60),
        "time_reasoning" => text(payload["time_reasoning"], 600),
        "space_reasoning" => text(payload["space_reasoning"], 600),
        "approach" => text(payload["approach"], 300),
        "concerns" => Array(payload["concerns"]).filter_map { |c| text(c, 300).presence }.first(8),
        # The analysis belongs to the exact code it read; `stale?` compares this.
        "solution_digest" => digest(solution),
        "analyzed_at" => Time.current.utc.iso8601,
        "model" => text(payload["model"], 100)
      }
    end

    def text(value, limit)
      return "" unless value.is_a?(String) || value.is_a?(Numeric)

      value.to_s.strip.first(limit).to_s
    end

    def digest(solution)
      Digest::SHA256.hexdigest(solution.to_s.strip)
    end

    # Whether a cached analysis describes code the owner has since changed. Shown as a warning
    # rather than thrown away: an analysis of the previous attempt is still worth reading.
    def stale?(row)
      analysis = row.analysis
      return false if analysis.blank?

      analysis["solution_digest"] != digest(row.solution)
    end
  end
end
