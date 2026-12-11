module AssessmentPrep
  # Renders a completed attempt's frozen result as Markdown, so a coding agent
  # can review it later without the PWA: served by
  # GET /api/prep/attempts/:id/report and printed by bin/prep-report. Weak items
  # come first, with the owner's answer, the key, and the reasoning side by side.
  class Report
    def initialize(attempt)
      @attempt = attempt
      @result = attempt.result
    end

    def to_markdown
      return "Attempt #{@attempt.id} is still in progress; there is no result yet." unless @attempt.completed?
      return repo_task_markdown if @attempt.kind == "repo_task"

      [ header, flags, breakdown, improvements, items ].flatten.compact.join("\n")
    end

    private

    def header
      title = Presenter::KIND_META.dig(@attempt.kind, "title")
      v = @result["verdict"] || {}
      [
        "# #{title}: attempt #{@attempt.id}",
        "",
        "- Completed: #{@attempt.completed_at&.iso8601} (took #{duration})",
        "- Score: **#{@result['score']}%**. Verdict: **#{v['label']}** (#{v['band']}). #{v['summary']}",
        "- Answered: #{@result['answered']} / #{@result['total']}#{@result['overtime'] ? ' (went past the time limit)' : ''}",
        ""
      ]
    end

    def repo_task_markdown
      r = @result
      v = r["verdict"] || {}
      review = r["review"] || {}
      lines = [
        "# AI-assisted repository task: attempt #{@attempt.id}",
        "",
        "- Scenario: #{r.dig('scenario', 'title')} (`#{r.dig('scenario', 'slug')}`, #{r.dig('scenario', 'difficulty')})",
        "- Assistant: #{r['assistant_mode'] == 'edit' ? 'could edit files' : 'chat only (open file)'}; #{r['assistant_messages']} messages",
        "- Completed: #{@attempt.completed_at&.iso8601} (took #{duration})#{r['overtime'] ? ', past the time limit' : ''}",
        "- Score: **#{r['score']}%**. Verdict: **#{v['label']}** (#{v['band']}). Solved #{r['solved']}/#{r['total']}; " \
          "regressions #{r.dig('regressions', 'passed')}/#{r.dig('regressions', 'total')} intact; " \
          "visible tests #{r.dig('visible', 'passed')}/#{r.dig('visible', 'total')}; test runs #{r['test_runs']}",
        ""
      ]
      lines += [ "## Red flags", "", *Array(r["red_flags"]).map { |f| "- #{f['message']}" }, "" ] if Array(r["red_flags"]).any?
      if review["status"] == "ready"
        lines += [ "## Review (#{review['model']})", "", review["summary"], "", "**Process.** #{review['process']}", "",
                   "**AI collaboration (#{review.dig('ai_collaboration', 'rating')}/5).**",
                   *Array(review.dig("ai_collaboration", "went_well")).map { |t| "- Went well: #{t}" },
                   *Array(review.dig("ai_collaboration", "improve")).map { |t| "- Improve: #{t}" }, "",
                   "**Code quality.** #{review['code_quality']}", "", "**Next time:**",
                   *Array(review["next_time"]).map { |t| "- #{t}" }, "" ]
      else
        lines += [ "## Review", "", "Written review: #{review['status']}#{review['error'] ? " (#{review['error']})" : ''}", "" ]
      end
      assessments = Array(review["behaviours"]).index_by { |b| b["id"] }
      lines += [ "## Behaviours", "" ]
      Array(r["behaviours"]).each do |b|
        lines += [ "### #{b['id']}: #{b['title']} (#{b['kind']}): #{b['passed']}/#{b['total']}#{b['solved'] ? ', solved' : ''}", "",
                   "- Symptom: #{b['symptom']}", "- Root cause: #{b['root_cause']}", "- Fix notes: #{b['fix_notes']}" ]
        lines << "- Review: #{assessments.dig(b['id'], 'assessment')}" if assessments[b["id"]]
        b["tests"].reject { |t| t["outcome"] == "passed" }.each { |t| lines << "- Failing: `#{t['name']}`" }
        lines << ""
      end
      lines += [ "## Your changes", "", *diff_blocks(r["your_changes"]), "## Reference fix", "", *diff_blocks(r["reference_changes"]) ]
      lines += [ "## Assistant transcript", "" ]
      @attempt.transcript.each do |m|
        edits = Array(m["edits"]).any? ? " _(edited #{m['edits'].join(', ')})_" : ""
        lines += [ "**#{m['role']}**#{m['open_file'].present? ? " (open: `#{m['open_file']}`)" : ''}#{edits}:", "", m["text"].to_s, "" ]
      end
      lines.join("\n")
    end

    def diff_blocks(changes)
      list = Array(changes)
      return [ "(none)", "" ] if list.empty?

      list.flat_map { |c| [ "`#{c['path']}` (#{c['status']})", "```diff", c["diff"], "```", "" ] }
    end

    def duration
      s = @attempt.duration_seconds.to_i
      format("%d:%02d", s / 60, s % 60)
    end

    def flags
      list = Array(@result["red_flags"])
      return [] if list.empty?

      [ "## Red flags", "", *list.map { |f| "- #{f['item_id'] ? "`#{f['item_id']}` " : ''}#{f['message']}" }, "" ]
    end

    def breakdown
      rows = Array(@result["by_principle"]).map { |r| "| #{r['name']} | #{r['score']}% | #{r['items']} |" }
      extra = Array(@result["by_type"] || @result["by_section"]).map { |r| "| #{r['name']} | #{r['score']}% | #{r['items']} |" }
      [ "## By principle (weakest first)", "", "| Principle | Score | Items |", "|---|---|---|", *rows, "",
        "## By #{@result['by_type'] ? 'item type' : 'section'}", "", "| | Score | Items |", "|---|---|---|", *extra, "" ]
    end

    def improvements
      [ "## What to improve", "", *Array(@result["improvements"]).map { |t| "- #{t}" }, "" ]
    end

    def items
      order = { "missed" => 0, "flagged" => 0, "unanswered" => 1, "partial" => 2, "correct" => 3, "unscored" => 4 }
      sorted = Array(@result["items"]).sort_by { |i| order.fetch(i["outcome"], 5) }
      [ "## Items (weakest first)", "", *sorted.map { |i| @attempt.kind == "work_simulation" ? sim_item(i) : style_item(i) } ]
    end

    def sim_item(i)
      lines = [ "### `#{i['id']}`: #{i['type_name']}, #{i['outcome']} (#{(i['score'] * 100).round}%)", "",
                "*#{i['channel']}* from #{i['from']}: **#{i['subject']}**  ", "Principles: #{Array(i['principles']).join(', ')}", "",
                i["context"].to_s.strip, "" ]
      lines += [ "```", i["exhibit"].to_s.rstrip, "```", "" ] if i["exhibit"].present?
      lines += [ "**#{i['prompt']}**", "" ]
      Array(i["options"]).each do |o|
        lines << "- (#{o['id']}) #{o['text']}  "
        lines << "  key: #{o['key_label']}; you: #{o['your'] || '-'}. #{o['rationale']}"
      end
      lines += [ "", "Flags: #{i['flags'].join(' ')}" ] if i["flags"].present?
      lines + [ "", "Why: #{i['explanation']}", "", "Next time: #{i['takeaway']}", "" ]
    end

    def style_item(i)
      statement = i["text"] ? "\"#{i['text']}\"" : "A: \"#{i.dig('statements', 'A')}\" / B: \"#{i.dig('statements', 'B')}\""
      [
        "### `#{i['id']}`: #{i['outcome']}#{i['impression'] ? ' (faking-good check)' : ''}",
        "",
        statement,
        "",
        "- You: #{i['your_label'] || '-'}; aligned: #{i['aligned_label']}; alignment #{(i['alignment'].to_f * 100).round}%",
        "- Principles: #{Array(i['principles']).join(', ')}#{i['consistency_group'] ? "; consistency group `#{i['consistency_group']}`" : ''}",
        "- Why: #{i['note']}",
        "- Next time: #{i['takeaway']}",
        ""
      ]
    end
  end
end
