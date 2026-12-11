module AssessmentPrep
  module RepoTask
    # The written review of a graded repository task: one OpenRouter call that
    # reads the scenario's secret notes, the hidden-test outcome, the owner's diff
    # next to the reference fix, and the assistant transcript, and says what went
    # well and what to do differently. The score itself stays deterministic
    # (RepoTask::Scorer); this only adds the "why" and the coaching.
    class Reviewer
      DEFAULT_MODEL = "anthropic/claude-sonnet-5.5".freeze
      MODEL_ENV = "PREP_REVIEW_MODEL".freeze
      MAX_DIFF_CHARS = 30_000
      MAX_TRANSCRIPT_CHARS = 20_000

      def self.model
        ENV[MODEL_ENV].presence || DEFAULT_MODEL
      end

      def initialize(attempt, client: nil)
        @attempt = attempt
        @result = attempt.result
        @client = client
      end

      # Returns the `review` Hash to store under result["review"].
      def call
        client = @client || OpenrouterClient.new(model: self.class.model)
        parsed = client.complete_json(messages, temperature: 0.2)
        return { "status" => "failed", "error" => "The reviewer returned no review." } unless parsed.is_a?(Hash)

        {
          "status" => "ready",
          "model" => client.model,
          "summary" => parsed["summary"].to_s,
          "behaviours" => Array(parsed["behaviours"]).select { |b| b.is_a?(Hash) }.map { |b| b.slice("id", "assessment").transform_values(&:to_s) },
          "process" => parsed["process"].to_s,
          "ai_collaboration" => collaboration(parsed["ai_collaboration"]),
          "code_quality" => parsed["code_quality"].to_s,
          "next_time" => Array(parsed["next_time"]).map(&:to_s).reject(&:blank?)
        }
      rescue OpenrouterClient::MissingApiKeyError
        { "status" => "skipped", "error" => "No OpenRouter key is configured, so there is no written review." }
      rescue OpenrouterClient::Error => e
        { "status" => "failed", "error" => "The review call failed (#{e.class.name.demodulize})." }
      end

      private

      def collaboration(raw)
        raw = {} unless raw.is_a?(Hash)
        {
          "rating" => raw["rating"].to_i.clamp(0, 5),
          "went_well" => Array(raw["went_well"]).map(&:to_s).reject(&:blank?),
          "improve" => Array(raw["improve"]).map(&:to_s).reject(&:blank?)
        }
      end

      def messages
        [ { role: "system", content: SYSTEM }, { role: "user", content: evidence } ]
      end

      SYSTEM = <<~PROMPT.freeze
        You review a candidate's practice run of an online SDE assessment task: fix reported issues in an
        unfamiliar Python repository within 60 minutes, with an AI assistant built into the IDE. Hidden
        tests have already graded the result; you explain it and coach. Be direct and specific, never
        flattering: quote the candidate's actual code and prompts when making a point, compare their fix
        with the reference fix, and name the concrete habit to change. Judge the AI use the way an
        assessor would: did they give it the right context, verify its answers with tests, understand
        the change before keeping it, and stay in control of the approach?

        Respond with a single JSON object and nothing else:
        {
          "summary": "3-5 sentences: the outcome and the main reason for it",
          "behaviours": [{"id": "b1", "assessment": "what they did for this issue vs the root cause and reference fix; why the hidden tests passed or failed"}],
          "process": "how they spent the session: reading, tracing, testing, order of work (infer from test runs, prompts and diff)",
          "ai_collaboration": {"rating": 1-5, "went_well": ["..."], "improve": ["..."]},
          "code_quality": "minimal and root-cause fix vs symptom patch; readability; anything risky",
          "next_time": ["3-5 concrete, actionable habits for the real assessment"]
        }
      PROMPT

      def evidence
        r = @result
        behaviours = Array(r["behaviours"]).map do |b|
          failing = b["tests"].reject { |t| t["outcome"] == "passed" }.map { |t| "    - #{t['name']}: #{t['message'].to_s.lines.last(3).join.strip}" }
          <<~TEXT
            - #{b['id']} (#{b['kind']}) #{b['title']}: #{b['passed']}/#{b['total']} hidden tests passed#{b['solved'] ? ' (solved)' : ''}
              symptom: #{b['symptom']}
              root cause: #{b['root_cause']}
              fix notes: #{b['fix_notes']}
            #{failing.join("\n")}
          TEXT
        end

        <<~TEXT
          # Scenario: #{r.dig('scenario', 'title')} (#{r.dig('scenario', 'difficulty')})
          Assistant mode: #{r['assistant_mode'] == 'edit' ? 'could see all files and edit them' : 'read-only, saw only the open file'}
          Score #{r['score']}% (#{r.dig('verdict', 'label')}); solved #{r['solved']}/#{r['total']}; regressions broken #{r.dig('regressions', 'broken').to_a.size}/#{r.dig('regressions', 'total')}; visible tests #{r.dig('visible', 'passed')}/#{r.dig('visible', 'total')}; test runs #{r['test_runs']}; time used #{@attempt.duration_seconds.to_i / 60} of #{@attempt.time_limit_seconds.to_i / 60} min#{r['overtime'] ? ' (overtime)' : ''}.
          Red flags: #{Array(r['red_flags']).map { |f| f['message'] }.join(' ').presence || 'none'}

          ## Task as shown to the candidate
          #{r.dig('scenario', 'prompt')}

          ## Behaviours (secret notes)
          #{behaviours.join}
          ## Regressions broken
          #{r.dig('regressions', 'broken').to_a.map { |t| "- #{t['name']}: #{t['message'].to_s.lines.last(3).join.strip}" }.join("\n").presence || 'none'}

          ## Candidate's changes
          #{diff_text(r['your_changes']).presence || '(no changes)'}

          ## Reference fix
          #{diff_text(r['reference_changes'])}

          ## Assistant transcript
          #{transcript}
        TEXT
      end

      def diff_text(changes)
        Array(changes).map { |c| "### #{c['path']} (#{c['status']})\n```diff\n#{c['diff']}\n```" }.join("\n").first(MAX_DIFF_CHARS)
      end

      def transcript
        return "(the assistant was not used)" if @attempt.transcript.empty?

        @attempt.transcript.map do |m|
          edits = Array(m["edits"]).any? ? " [edited: #{m['edits'].join(', ')}]" : ""
          where = m["open_file"].present? ? " (open: #{m['open_file']})" : ""
          "**#{m['role']}**#{where}#{edits}: #{m['text']}"
        end.join("\n\n").last(MAX_TRANSCRIPT_CHARS)
      end
    end
  end
end
