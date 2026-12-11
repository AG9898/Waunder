module AssessmentPrep
  # Coerces client-submitted answers into the one shape the scorers accept, per
  # item type, and drops anything else: unknown item ids, option ids that were
  # not on screen, out-of-range scale values, a half-filled most/least pair, or a
  # rank that is not a full permutation. A dropped answer scores as unanswered.
  #
  #   rate       {"a" => 1..4, ...}   (only options that were rated)
  #   mostleast  {"most" => id, "least" => id}  (different ids)
  #   choice     "id"
  #   rank       ["id", ...]  (every option exactly once)
  #   pair       1..4  (position on the displayed scale, 1 = strongly the left statement)
  #   likert     1..5  (1 = strongly disagree)
  module Responses
    module_function

    def normalize(kind, layout, raw)
      raw = raw.to_unsafe_h if raw.respond_to?(:to_unsafe_h)
      return {} unless raw.is_a?(Hash)

      layout.each_with_object({}) do |entry, out|
        id = entry["item_id"]
        next unless raw.key?(id)

        item = Bank.item(kind, id)
        next if item.nil?

        value = coerce(item, raw[id])
        out[id] = value unless value.nil?
      end
    end

    def coerce(item, value)
      option_ids = Array(item["options"]).map { |o| o["id"] }

      case item["type"]
      when "rate"
        return nil unless value.is_a?(Hash)

        ratings = value.to_h.each_with_object({}) do |(k, v), h|
          n = int(v)
          h[k.to_s] = n if option_ids.include?(k.to_s) && n&.between?(1, 4)
        end
        ratings.presence
      when "mostleast"
        return nil unless value.is_a?(Hash)

        most = value["most"].to_s
        least = value["least"].to_s
        return nil unless option_ids.include?(most) && option_ids.include?(least) && most != least

        { "most" => most, "least" => least }
      when "choice"
        option_ids.include?(value.to_s) ? value.to_s : nil
      when "rank"
        order = Array(value).map(&:to_s)
        order.sort == option_ids.sort ? order : nil
      when "pair"
        n = int(value)
        n if n&.between?(1, 4)
      when "likert"
        n = int(value)
        n if n&.between?(1, 5)
      end
    end

    def int(value)
      Integer(value, exception: false) if value.is_a?(Integer) || value.to_s.match?(/\A\d+\z/)
    end
  end
end
