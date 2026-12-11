module AssessmentPrep
  # Draws the items for a new attempt, deterministically from `seed`, and records
  # them as the attempt's `layout`: one entry per item, in presentation order, with
  # the shuffled option order (simulation) or the A/B side swap (paired survey
  # statements). The scorer reads the same layout back, so a response is always
  # interpreted against what was actually on screen.
  class Sampler
    SIMULATION_QUOTAS = { "rate" => 6, "mostleast" => 5, "choice" => 4, "rank" => 3 }.freeze
    STYLE_GROUPS_PER_SECTION = 4
    STYLE_IMPRESSION_PER_SECTION = 2

    def initialize(kind:, seed:, avoid_ids: [])
      @kind = kind
      @rng = Random.new(seed)
      @avoid = avoid_ids.to_set
    end

    def layout
      case @kind
      when "work_simulation" then simulation_layout
      when "work_style" then style_layout
      else raise ArgumentError, "unknown prep kind: #{@kind}"
      end
    end

    private

    # Stratified by type. Items from the previous attempt are skipped whenever
    # the type still has enough fresh ones, so back-to-back runs differ.
    def simulation_layout
      by_type = Bank.simulation.fetch("items").group_by { |item| item["type"] }

      picked = SIMULATION_QUOTAS.flat_map do |type, quota|
        pool = by_type.fetch(type, [])
        fresh = pool.reject { |item| @avoid.include?(item["id"]) }
        source = fresh.size >= quota ? fresh : pool
        source.sample(quota, random: @rng)
      end

      picked.shuffle(random: @rng).map do |item|
        {
          "item_id" => item["id"],
          "option_order" => item.fetch("options").map { |o| o["id"] }.shuffle(random: @rng)
        }
      end
    end

    # Whole consistency groups are drawn first, so the consistency check always
    # has pairs to compare; then the faking-good probes; then fill.
    def style_layout
      Bank.style_sections.flat_map do |section|
        items = Bank.style.fetch("items").select { |item| item["section"] == section["id"] }
        target = section.fetch("item_count")
        chosen = []

        groups = items.select { |i| i["consistency_group"].present? }.group_by { |i| i["consistency_group"] }
        groups.keys.sample(STYLE_GROUPS_PER_SECTION, random: @rng).each do |key|
          chosen.concat(groups[key]) if chosen.size + groups[key].size <= target
        end

        impression = items.select { |i| i["impression"] }
        chosen.concat(impression.sample(STYLE_IMPRESSION_PER_SECTION, random: @rng))

        rest = items - chosen
        fresh = rest.reject { |i| @avoid.include?(i["id"]) }
        need = target - chosen.size
        fill = fresh.size >= need ? fresh.sample(need, random: @rng) : fresh + (rest - fresh).sample(need - fresh.size, random: @rng)
        chosen.concat(fill)

        chosen.first(target).shuffle(random: @rng).map do |item|
          entry = { "item_id" => item["id"], "section" => section["id"] }
          entry["flip"] = @rng.rand < 0.5 if item["type"] == "pair"
          entry
        end
      end
    end
  end
end
