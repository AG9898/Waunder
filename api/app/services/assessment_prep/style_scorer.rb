module AssessmentPrep
  # Scores a work-style survey attempt harshly and builds its review snapshot.
  #
  # Alignment per scored item (0..1, unanswered = 0). Only the strong end of
  # the scale earns full credit, because the real survey separates candidates
  # who lean toward a behaviour from those who clearly hold it:
  #   pair    strongly aligned 1.0, somewhat aligned 0.6, somewhat opposite 0.25,
  #           strongly opposite 0. `aligned: none` items are unscored filler.
  #   likert  5-point; full agreement 1.0, agree 0.6, neutral 0.2, then 0.05 and 0
  #           (mirrored for negatively keyed statements).
  #
  # Three integrity checks run on top:
  #   consistency   items sharing a consistency_group whose alignment differs by
  #                 0.6 or more contradict each other.
  #   impression    faking-good probes: strong agreement counts 1, agreement 0.5.
  #   fence-sitting more than 30% of agree/disagree answers on the neutral point.
  #
  # Verdict: "strong" needs >= 80% overall, no principle under 60% (with two or
  # more items), at most one contradiction and an impression score under 1;
  # >= 65% is "borderline"; otherwise "at_risk". Three or more contradictions,
  # an impression score of 2 or more, or fence-sitting each drop it one band.
  class StyleScorer
    PAIR_CREDIT = { 1 => 1.0, 2 => 0.6, 3 => 0.25, 4 => 0.0 }.freeze
    LIKERT_CREDIT = { 5 => 1.0, 4 => 0.6, 3 => 0.2, 2 => 0.05, 1 => 0.0 }.freeze
    PAIR_LABELS = { 1 => "Strongly A", 2 => "Somewhat A", 3 => "Somewhat B", 4 => "Strongly B" }.freeze
    LIKERT_LABELS = { 1 => "Strongly disagree", 2 => "Disagree", 3 => "Neutral", 4 => "Agree", 5 => "Strongly agree" }.freeze
    CONTRADICTION_SPREAD = 0.6
    STRONG = 80
    BORDERLINE = 65

    def initialize(attempt)
      @attempt = attempt
    end

    def call
      items = @attempt.layout.map { |entry| score_item(entry) }
      scored = items.select { |i| i[:scored] }
      pct = scored.empty? ? 0.0 : (scored.sum { |i| i[:alignment] } / scored.size * 100).round(1)

      by_principle = breakdown(scored)
      by_section = Bank.style_sections.map do |section|
        rows = scored.select { |i| i[:section] == section["id"] }
        { key: section["id"], name: section["title"], items: rows.size,
          score: rows.empty? ? 0.0 : (rows.sum { |i| i[:alignment] } / rows.size * 100).round(1) }
      end
      contradictions = contradictions(items)
      impression = items.select { |i| i[:impression] }.sum { |i| i[:impression_weight] }
      likert = items.select { |i| i[:type] == "likert" && !i[:impression] && i[:answered] }
      neutral_share = likert.empty? ? 0.0 : likert.count { |i| i[:response] == 3 }.fdiv(likert.size)
      fence_sitting = neutral_share > 0.3

      flags = []
      flags << "#{contradictions.size} contradictory answer pair(s) across items that measure the same trait." if contradictions.any?
      if impression >= 1
        flags << "Faking-good check: you strongly endorsed unrealistic self-descriptions (score #{impression}). " \
                 "Real surveys discount the whole profile when this happens."
      end
      flags << "Fence-sitting: #{(neutral_share * 100).round}% of agree/disagree answers were neutral." if fence_sitting

      {
        kind: "work_style",
        score: pct,
        answered: items.count { |i| i[:answered] },
        total: items.size,
        verdict: verdict(pct, by_principle, contradictions.size, impression, fence_sitting),
        red_flags: flags.map { |message| { item_id: nil, message: message } },
        contradictions: contradictions,
        impression_score: impression,
        by_principle: by_principle,
        by_section: by_section,
        improvements: improvements(by_principle, contradictions, impression, fence_sitting, items),
        items: items
      }.deep_stringify_keys
    end

    private

    def score_item(entry)
      item = Bank.item("work_style", entry["item_id"])
      response = @attempt.responses[item["id"]]
      impression = item["impression"] == true
      base = {
        id: item["id"],
        type: item["type"],
        section: entry["section"],
        principles: Array(item["principles"]).map { |k| Bank.principle_name(k) },
        principle_keys: Array(item["principles"]),
        consistency_group: item["consistency_group"],
        impression: impression,
        response: response,
        answered: !response.nil?,
        note: item["note"],
        takeaway: item["takeaway"]
      }
      item["type"] == "pair" ? pair_item(base, item, entry, response) : likert_item(base, item, response, impression)
    end

    # The response is a position on the displayed scale; `flip` means statement
    # B was shown on the left, so the position is mirrored back to A/B terms.
    def pair_item(base, item, entry, response)
      as_a = response && (entry["flip"] ? 5 - response : response)
      aligned = item["aligned"]
      scored = %w[a b].include?(aligned)
      alignment = if !scored || as_a.nil? then 0.0
      else PAIR_CREDIT.fetch(aligned == "a" ? as_a : 5 - as_a)
      end
      left, right = entry["flip"] ? %w[b a] : %w[a b]

      base.merge(
        statements: { "A" => item[left], "B" => item[right] },
        your_label: response && PAIR_LABELS[response],
        aligned_label: scored ? "Strongly #{left == aligned ? 'A' : 'B'}" : "No preference (unscored)",
        scored: scored,
        alignment: alignment.round(3),
        outcome: outcome(scored, response, alignment)
      )
    end

    def likert_item(base, item, response, impression)
      positive = item["direction"] != "negative"
      scored = !impression
      alignment = response.nil? || !scored ? 0.0 : LIKERT_CREDIT.fetch(positive ? response : 6 - response)
      weight = impression ? { 5 => 1.0, 4 => 0.5 }.fetch(response, 0.0) : 0.0

      base.merge(
        text: item["text"],
        your_label: response && LIKERT_LABELS[response],
        aligned_label: impression ? "Not strongly agree (faking-good check)" : (positive ? "Strongly agree" : "Strongly disagree"),
        scored: scored,
        alignment: alignment.round(3),
        impression_weight: weight,
        outcome: impression ? (weight.positive? ? "flagged" : (response ? "correct" : "unanswered")) : outcome(scored, response, alignment)
      )
    end

    def outcome(scored, response, alignment)
      return "unscored" unless scored
      return "unanswered" if response.nil?
      return "correct" if alignment >= 0.95
      return "partial" if alignment >= 0.5

      "missed"
    end

    def contradictions(items)
      items.select { |i| i[:consistency_group].present? && i[:scored] && i[:answered] }
           .group_by { |i| i[:consistency_group] }
           .filter_map do |group, rows|
             next if rows.size < 2

             spread = rows.map { |r| r[:alignment] }.minmax.then { |lo, hi| hi - lo }
             next if spread < CONTRADICTION_SPREAD

             { group: group, item_ids: rows.map { |r| r[:id] }, spread: spread.round(2) }
           end
    end

    def breakdown(scored)
      groups = Hash.new { |h, k| h[k] = [] }
      scored.each { |i| i[:principle_keys].each { |k| groups[k] << i[:alignment] } }
      groups.map do |key, values|
        { key: key, name: Bank.principle_name(key), items: values.size, score: (values.sum / values.size * 100).round(1) }
      end.sort_by { |row| row[:score] }
    end

    def verdict(pct, by_principle, contradiction_count, impression, fence_sitting)
      weakest = by_principle.select { |row| row[:items] >= 2 }.map { |row| row[:score] }.min || 100
      band = if pct >= STRONG && weakest >= 60 && contradiction_count <= 1 && impression < 1 then 0
      elsif pct >= BORDERLINE then 1
      else 2
      end
      band += 1 if contradiction_count >= 3
      band += 1 if impression >= 2
      band += 1 if fence_sitting
      band = band.clamp(0, 2)

      label, summary = [
        [ "Strong fit", "Your profile reads as consistently aligned. Make sure the real thing is also an honest description of you." ],
        [ "Borderline", "Some of your answers lean away from the profile, or contradict each other. See the flagged items." ],
        [ "Likely screened out", "As it stands, this profile would likely stop the application here. Review the principles below." ]
      ][band]
      { band: %w[strong borderline at_risk][band], label: label, summary: summary }
    end

    def improvements(by_principle, contradictions, impression, fence_sitting, items)
      tips = []
      if contradictions.any?
        tips << "Your answers contradicted each other on #{contradictions.map { |c| c[:group].to_s.tr('-', ' ') }.join(', ')}. " \
                "The survey asks about the same trait in different words; decide what you actually do and answer it the same way every time."
      end
      if impression.positive?
        tips << "Don't claim perfection (never a bug, always on time, never disagreed). Honest people admit occasional failure, " \
                "and the faking-good probes exist to catch the opposite."
      end
      tips << "Commit to a side. Neutral answers score almost nothing and read as indecision." if fence_sitting
      unanswered = items.count { |i| !i[:answered] && i[:scored] }
      tips << "#{unanswered} scored item(s) were left blank." if unanswered.positive?

      by_principle.select { |row| row[:score] < 70 }.first(3).each do |row|
        coaching = Bank.principles.dig(row[:key], "coaching")
        tips << "#{row[:name]} (#{row[:score].round}%): #{coaching}" if coaching
      end
      tips << "No principle scored under 70%. Hold this profile, and aim for 'strongly' only where it is genuinely true of you." if tips.empty?
      tips
    end
  end
end
