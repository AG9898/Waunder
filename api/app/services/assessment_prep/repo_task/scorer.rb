module AssessmentPrep
  module RepoTask
    # Scores a repository task from the hidden-test run the browser reports after
    # submit. Deliberately strict, like the real grader:
    #
    #   - each behaviour earns the share of its hidden tests that pass, and only
    #     counts as solved when every one does (a patch for the report's one
    #     example usually passes one test and fails its edge cases);
    #   - every broken regression test (existing behaviour the fix damaged) costs
    #     REGRESSION_PENALTY points;
    #   - a suite that fails to collect (syntax error, broken import) scores 0;
    #   - going past the time limit drops the verdict one band.
    #
    # The returned Hash is the frozen review snapshot: behaviours with their
    # secret root cause and fix notes, the owner's diff next to the reference
    # fix's, and a `review` slot the LLM reviewer fills in afterwards.
    class Scorer
      REGRESSION_PENALTY = 10
      GRACE_SECONDS = 60
      BANDS = %w[strong borderline at_risk].freeze
      VERDICTS = {
        "strong" => [ "Likely pass", "Every reported behaviour fixed with nothing else broken." ],
        "borderline" => [ "Borderline", "Partly fixed: the hidden tests found cases your change does not handle." ],
        "at_risk" => [ "Likely screened out", "Most of the hidden tests still fail, or the fix broke existing behaviour." ]
      }.freeze

      def initialize(attempt, task:, results:, submitted_at:)
        @attempt = attempt
        @task = task
        @results = results
        @submitted_at = submitted_at
      end

      def call
        hidden = tests("hidden")
        visible = tests("visible")
        collection_error = hidden.empty? || hidden.any? { |t| t["outcome"] == "error" && !t["nodeid"].include?("::") }
        behaviours = score_behaviours(hidden)
        regressions = hidden.select { |t| name(t).start_with?("test_regression_") }
        broken = regressions.reject { |t| passed?(t) }

        raw = behaviours.empty? ? 0.0 : behaviours.sum { |b| b["credit"] } / behaviours.size * 100
        score = collection_error ? 0.0 : (raw - (REGRESSION_PENALTY * broken.size)).clamp(0, 100).round(1)
        overtime = overtime?
        band = band_for(score, behaviours, broken, overtime, collection_error)
        files = Files.current(@attempt, @task)

        {
          "score" => score,
          "verdict" => verdict(band),
          "scenario" => @task.slice("slug", "title", "difficulty", "prompt"),
          "assistant_mode" => @attempt.layout.first&.fetch("assistant_mode", nil),
          "overtime" => overtime,
          "collection_error" => collection_error,
          "solved" => behaviours.count { |b| b["solved"] },
          "total" => behaviours.size,
          "behaviours" => behaviours,
          "regressions" => { "passed" => regressions.size - broken.size, "total" => regressions.size,
                             "broken" => broken.map { |t| test_row(t) } },
          "visible" => { "passed" => visible.count { |t| passed?(t) }, "total" => visible.size,
                         "failing" => visible.reject { |t| passed?(t) }.map { |t| test_row(t) } },
          "test_runs" => @attempt.responses["test_runs"].to_i,
          "assistant_messages" => @attempt.transcript.count { |m| m["role"] == "user" },
          "red_flags" => red_flags(broken, visible, overtime, collection_error),
          "your_changes" => LineDiff.files(@task.fetch("starter"), files),
          "reference_changes" => LineDiff.files(@task.fetch("starter"), @task.fetch("starter").merge(@task.fetch("reference"))),
          "review" => { "status" => "pending" }
        }
      end

      private

      def tests(target)
        Array(@results[target]).filter_map do |t|
          t = t.respond_to?(:to_unsafe_h) ? t.to_unsafe_h : t
          next unless t.is_a?(Hash) && t["nodeid"].is_a?(String)

          { "nodeid" => t["nodeid"], "outcome" => t["outcome"].to_s, "message" => t["message"].to_s.last(1500) }
        end
      end

      def name(test)
        test["nodeid"].split("::").last.to_s
      end

      def passed?(test)
        test["outcome"] == "passed"
      end

      def test_row(test)
        { "name" => name(test), "outcome" => test["outcome"], "message" => test["message"] }
      end

      def score_behaviours(hidden)
        Array(@task["behaviours"]).map do |behaviour|
          mine = hidden.select { |t| name(t).start_with?("test_#{behaviour['id']}_") }
          passing = mine.count { |t| passed?(t) }
          credit = mine.empty? ? 0.0 : passing.to_f / mine.size
          behaviour.slice("id", "kind", "title", "symptom", "root_cause", "fix_notes").merge(
            "passed" => passing,
            "total" => mine.size,
            "credit" => credit.round(3),
            "solved" => !mine.empty? && passing == mine.size,
            "tests" => mine.map { |t| test_row(t) }
          )
        end
      end

      def overtime?
        deadline = @attempt.deadline_at
        deadline.present? && @submitted_at > deadline + GRACE_SECONDS
      end

      def band_for(score, behaviours, broken, overtime, collection_error)
        return "at_risk" if collection_error

        index = if behaviours.all? { |b| b["solved"] } && broken.empty? then 0
        elsif score >= 60 && broken.size <= 1 then 1
        else 2
        end
        index += 1 if overtime
        BANDS[[ index, 2 ].min]
      end

      def verdict(band)
        label, summary = VERDICTS.fetch(band)
        { "band" => band, "label" => label, "summary" => summary }
      end

      def red_flags(broken, visible, overtime, collection_error)
        flags = []
        flags << "The hidden suite could not even load your code (syntax error or broken import), so everything scored 0." if collection_error
        broken.each { |t| flags << "Your change broke existing behaviour: #{name(t)}." }
        failing = visible.reject { |t| passed?(t) }
        flags << "You submitted with #{failing.size} visible test#{'s' if failing.size != 1} still failing." if failing.any?
        flags << "You never ran the tests before submitting." if @attempt.responses["test_runs"].to_i.zero?
        flags << "You went past the #{@attempt.time_limit_seconds.to_i / 60}-minute limit (the real assessment ends the section)." if overtime
        flags.map { |message| { "message" => message } }
      end
    end
  end
end
