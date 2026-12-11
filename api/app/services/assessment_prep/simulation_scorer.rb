module AssessmentPrep
  # Scores a work-simulation attempt deliberately harshly and builds the frozen
  # review snapshot stored in `prep_attempts.result`.
  #
  # Per item (0..1, unanswered = 0):
  #   rate       mean over options: exact 1.0, off by one 0.4, off by two 0,
  #              off by three -0.5 (an inverted judgment), clamped to 0..1.
  #              Rating a very ineffective response as effective, or the reverse,
  #              also raises a red flag.
  #   mostleast  0.5 for each correct pick; choosing the key's least-effective as
  #              most (or the reverse) zeroes the item and raises a red flag.
  #   choice     the chosen option's credit (1, 0.25 or 0).
  #   rank       (1 - footrule distance / max distance)^2.
  #
  # Verdict: >= 85% and at most one red flag is "strong"; >= 72% "borderline";
  # otherwise "at_risk". Three or more red flags, or submitting past the time
  # limit (the real timer would have cut you off), drops it one band.
  class SimulationScorer
    RATE_CREDIT = { 0 => 1.0, 1 => 0.4, 2 => 0.0, 3 => -0.5 }.freeze
    STRONG = 85
    BORDERLINE = 72
    OVERTIME_GRACE = 60.seconds
    SCALE = { 1 => "Very ineffective", 2 => "Somewhat ineffective", 3 => "Somewhat effective", 4 => "Very effective" }.freeze

    TYPE_NAMES = {
      "rate" => "Rate each response",
      "mostleast" => "Most / least effective",
      "choice" => "Technical judgment",
      "rank" => "Prioritisation"
    }.freeze

    TYPE_COACHING = {
      "rate" => "Rate each option on its own merits, not against the others. Several options can be equally good " \
                "or bad. Reserve the extremes for responses that clearly help or harm the customer or the team.",
      "mostleast" => "Find the least effective option first: it's usually the one that hides information, bypasses " \
                     "the team or ignores the customer. Then choose the most effective from what is left.",
      "choice" => "Read the exhibit line by line before reading the options, and note what changed and when. Choose " \
                  "the answer the evidence supports, not the most familiar story.",
      "rank" => "Customer impact and anything time-critical or irreversible come first, communication second, and " \
                "nice-to-haves last. Don't put a long-term fix ahead of stopping the bleeding."
    }.freeze

    def initialize(attempt, submitted_at: Time.current)
      @attempt = attempt
      @submitted_at = submitted_at
    end

    def call
      items = @attempt.layout.map { |entry| score_item(entry) }
      total = items.sum { |i| i[:score] }
      pct = items.empty? ? 0.0 : (total / items.size * 100).round(1)
      flags = items.flat_map { |i| i[:flags].map { |f| { item_id: i[:id], message: f } } }
      overtime = overtime?

      by_principle = breakdown(items) { |i| i[:principle_keys] }
      by_type = breakdown(items) { |i| [ i[:type] ] }.map { |row| row.merge(name: TYPE_NAMES[row[:key]]) }

      {
        kind: "work_simulation",
        score: pct,
        answered: items.count { |i| i[:answered] },
        total: items.size,
        overtime: overtime,
        verdict: verdict(pct, flags.size, overtime),
        red_flags: flags,
        by_principle: by_principle,
        by_type: by_type,
        improvements: improvements(by_principle, by_type, items, overtime),
        items: items.map { |i| i.except(:principle_keys) }
      }.deep_stringify_keys
    end

    private

    def overtime?
      deadline = @attempt.deadline_at
      deadline.present? && @submitted_at > deadline + OVERTIME_GRACE
    end

    def score_item(entry)
      item = Bank.item("work_simulation", entry["item_id"])
      response = @attempt.responses[item["id"]]
      flags = []
      score =
        if response.nil?
          0.0
        else
          send("score_#{item['type']}", item, response, flags)
        end

      options_by_id = item.fetch("options").index_by { |o| o["id"] }
      {
        id: item["id"],
        type: item["type"],
        type_name: TYPE_NAMES[item["type"]],
        channel: item["channel"],
        from: item["from"],
        subject: item["subject"],
        context: item["context"],
        exhibit: item["exhibit"],
        prompt: item["prompt"],
        principle_keys: item["principles"],
        principles: item["principles"].map { |k| Bank.principle_name(k) },
        options: entry["option_order"].map do |id|
          o = options_by_id.fetch(id)
          { id: id, text: o["text"], key: o["key"], key_label: key_label(item["type"], o["key"]),
            rationale: o["rationale"], your: your_answer(item["type"], response, id) }
        end,
        response: response,
        answered: !response.nil?,
        score: score.round(3),
        outcome: outcome(response, score),
        flags: flags,
        explanation: item["explanation"],
        takeaway: item["takeaway"]
      }
    end

    def score_rate(item, response, flags)
      credits = item.fetch("options").map do |o|
        given = response[o["id"]]
        next RATE_CREDIT[3] if given.nil?

        if (o["key"] == 1 && given >= 3) || (o["key"] == 4 && given <= 2)
          flags << "Rated \"#{o['text'].truncate(70)}\" as #{SCALE[given].downcase}; the key is #{SCALE[o['key']].downcase}."
        end
        RATE_CREDIT.fetch((given - o["key"]).abs)
      end
      (credits.sum / credits.size).clamp(0.0, 1.0)
    end

    def score_mostleast(item, response, flags)
      keys = item.fetch("options").to_h { |o| [ o["id"], o["key"] ] }
      most = keys.max_by { |_, k| k }.first
      least = keys.min_by { |_, k| k }.first

      if response["most"] == least || response["least"] == most
        flags << "Inverted judgment: picked the least effective response as most effective (or the reverse)."
        return 0.0
      end

      (response["most"] == most ? 0.5 : 0) + (response["least"] == least ? 0.5 : 0)
    end

    def score_choice(item, response, _flags)
      item.fetch("options").find { |o| o["id"] == response }&.dig("key").to_f
    end

    def score_rank(item, response, flags)
      keys = item.fetch("options").to_h { |o| [ o["id"], o["key"] ] }
      n = keys.size
      distance = response.each_with_index.sum { |id, idx| (idx + 1 - keys.fetch(id)).abs }
      max = (n * n) / 2
      first = keys.key(1)
      flags << "Put the most urgent task (key position 1) at position #{response.index(first) + 1}." if response.index(first).to_i >= 1
      ((1 - distance.to_f / max)**2).clamp(0.0, 1.0)
    end

    def key_label(type, key)
      case type
      when "rate", "mostleast" then SCALE[key]
      when "choice" then key.to_f >= 1 ? "Best answer" : (key.to_f.positive? ? "Partial credit" : "Incorrect")
      when "rank" then "Position #{key}"
      end
    end

    def your_answer(type, response, option_id)
      return nil if response.nil?

      case type
      when "rate" then response[option_id] && SCALE[response[option_id]]
      when "mostleast"
        { response["most"] => "Your most effective", response["least"] => "Your least effective" }[option_id]
      when "choice" then response == option_id ? "Your choice" : nil
      when "rank" then "Your position #{response.index(option_id) + 1}"
      end
    end

    def outcome(response, score)
      return "unanswered" if response.nil?
      return "correct" if score >= 0.95
      return "partial" if score >= 0.5

      "missed"
    end

    def breakdown(items)
      groups = Hash.new { |h, k| h[k] = [] }
      items.each { |i| yield(i).each { |key| groups[key] << i[:score] } }
      groups.map do |key, scores|
        { key: key, name: Bank.principle_name(key), items: scores.size, score: (scores.sum / scores.size * 100).round(1) }
      end.sort_by { |row| row[:score] }
    end

    def verdict(pct, flag_count, overtime)
      band = if pct >= STRONG && flag_count <= 1 then 0
      elsif pct >= BORDERLINE then 1
      else 2
      end
      band += 1 if flag_count >= 3
      band += 1 if overtime
      band = band.clamp(0, 2)

      label, summary = [
        [ "Likely pass", "Your judgment broadly matches what the assessment rewards. Keep the streak going with fresh items." ],
        [ "Borderline", "You're close, but in a competitive pool this is a coin flip. Work on the weak principles below." ],
        [ "Likely screened out", "At this level the real section would probably hold you back. Study the reviews below before your next attempt." ]
      ][band]
      { band: %w[strong borderline at_risk][band], label: label, summary: summary }
    end

    def improvements(by_principle, by_type, items, overtime)
      tips = []
      tips << "You went past the 45-minute limit. Practise at about 2 minutes 30 seconds per item; the real timer won't wait." if overtime
      unanswered = items.count { |i| !i[:answered] }
      tips << "#{unanswered} item(s) were left unanswered and scored zero. Always answer, even if you have to guess." if unanswered.positive?

      by_principle.select { |row| row[:score] < 80 && row[:items] >= 1 }.first(3).each do |row|
        coaching = Bank.principles.dig(row[:key], "coaching")
        tips << "#{row[:name]} (#{row[:score].round}%): #{coaching}" if coaching
      end
      by_type.select { |row| row[:score] < 75 }.each do |row|
        tips << "#{row[:name]} (#{row[:score].round}%): #{TYPE_COACHING[row[:key]]}"
      end
      tips << "No principle scored under 80%. Next, aim to finish faster and with zero red flags." if tips.empty?
      tips
    end
  end
end
