module AssessmentPrep
  # The coding-practice checklist: the Blind 75 from config merged with the
  # owner's saved PrepProblemNote rows, plus the problems the owner added by
  # hand. Also renders the Markdown export (for an agent to review) and applies
  # the idempotent JSON import used by bin/prep-problems-import.
  module Problems
    IMPORT_VERSION = 1
    CUSTOM_FIELDS = %w[title url difficulty category].freeze
    EDITABLE_FIELDS = %w[status notes solution].freeze

    class ImportError < StandardError; end

    module_function

    # GET /api/prep/problems
    def payload
      rows = PrepProblemNote.all.index_by(&:problem_slug)
      categories = Bank.blind75.fetch("categories").map do |category|
        {
          "name" => category.fetch("name"),
          "problems" => category.fetch("problems").map { |problem| present_blind75(problem.merge("category" => category.fetch("name")), rows[problem["slug"]]) }
        }
      end
      custom = rows.values.select(&:custom?).sort_by { |row| [ -row.created_at.to_f, -row.id ] }.map { |row| present_custom(row) }
      blind75 = categories.flat_map { |category| category["problems"] }

      {
        "categories" => categories,
        "custom" => custom,
        "summary" => summary(blind75 + custom).merge("blind75" => summary(blind75))
      }
    end

    def summary(problems)
      counts = problems.map { |problem| problem["status"] }.tally
      { "total" => problems.size, "by_status" => PrepProblemNote::STATUSES.index_with { |status| counts.fetch(status, 0) } }
    end

    def present(row)
      row.custom? ? present_custom(row) : present_blind75(Bank.blind75_problems.fetch(row.problem_slug), row)
    end

    def present_blind75(problem, row)
      {
        "slug" => problem.fetch("slug"),
        "source" => "blind75",
        "title" => problem.fetch("title"),
        "category" => problem.fetch("category"),
        "difficulty" => problem.fetch("difficulty"),
        "leetcode_url" => problem["leetcode_url"],
        "neetcode_url" => problem["neetcode_url"],
        "checks" => problem["checks"] || [],
        "url" => nil,
        "status" => row&.status || "not_started",
        "notes" => row&.notes.to_s,
        "solution" => row&.solution.to_s,
        "analysis" => analysis_for(row),
        "updated_at" => row&.updated_at&.iso8601
      }
    end

    # The cached complexity analysis, flagged when the solution has moved on since.
    def analysis_for(row)
      return nil if row.nil? || row.analysis.blank?

      row.analysis.merge("stale" => SolutionAnalyzer.stale?(row))
    end

    def present_custom(row)
      {
        "slug" => row.problem_slug,
        "source" => "custom",
        "title" => row.title,
        "category" => row.category,
        "difficulty" => row.difficulty,
        "leetcode_url" => nil,
        "neetcode_url" => nil,
        "checks" => [],
        "url" => row.url,
        "status" => row.status,
        "notes" => row.notes,
        "solution" => row.solution,
        "analysis" => analysis_for(row),
        "updated_at" => row.updated_at&.iso8601
      }
    end

    # Every problem the owner has touched (a status other than not_started, or
    # any notes or solution), Blind 75 in list order and then custom entries.
    def to_markdown
      data = payload
      touched = ->(problem) { problem["status"] != "not_started" || problem["notes"].present? || problem["solution"].present? }
      blind75 = data["categories"].flat_map { |category| category["problems"] }.select(&touched)
      custom = data["custom"].select(&touched).reverse
      solved = data.dig("summary", "blind75", "by_status", "solved")

      lines = [ "# Coding practice notes", "",
                "Blind 75: #{solved}/#{data.dig('summary', 'blind75', 'total')} solved. " \
                "Status counts (all problems): #{data.dig('summary', 'by_status').map { |s, n| "#{s} #{n}" }.join(', ')}.", "" ]
      if blind75.empty? && custom.empty?
        lines << "No problems touched yet."
        return lines.join("\n") + "\n"
      end

      blind75.group_by { |problem| problem["category"] }.each do |category, problems|
        lines << "## #{category}" << ""
        problems.each { |problem| lines.concat(problem_markdown(problem)) }
      end
      if custom.any?
        lines << "## My other problems" << ""
        custom.each { |problem| lines.concat(problem_markdown(problem)) }
      end
      lines.join("\n").rstrip + "\n"
    end

    def problem_markdown(problem)
      meta = [ problem["difficulty"], problem["status"].tr("_", " ") ].compact
      links = [ problem["leetcode_url"], problem["neetcode_url"], problem["url"] ].compact
      lines = [ "### #{problem['title']} (#{meta.join(', ')})", "" ]
      lines << "Category: #{problem['category']}" << "" if problem["source"] == "custom" && problem["category"].present?
      lines << links.join(" · ") << "" if links.any?
      lines << "Updated: #{problem['updated_at']}" << "" if problem["updated_at"]
      lines << "#### Notes" << "" << (problem["notes"].presence || "_none_") << ""
      lines << "#### Solution" << ""
      if problem["solution"].present?
        fence = "`" * [ 3, problem["solution"].scan(/`+/).map(&:size).max.to_i + 1 ].max
        lines << "#{fence}python" << problem["solution"].rstrip << fence
      else
        lines << "_none_"
      end
      lines << ""
    end

    # {version: 1, problems: [{slug, source?, title?, url?, difficulty?, category?, status, notes, solution}]}
    # Upserts by slug (Blind 75) or by slug/title (custom); running it twice
    # changes nothing the second time. All or nothing.
    def import!(data)
      raise ImportError, "expected a JSON object" unless data.is_a?(Hash)
      raise ImportError, "unsupported version #{data['version'].inspect} (expected #{IMPORT_VERSION})" unless data["version"] == IMPORT_VERSION
      items = data["problems"]
      raise ImportError, "problems must be an array" unless items.is_a?(Array)

      counts = { "created" => 0, "updated" => 0, "unchanged" => 0 }
      PrepProblemNote.transaction do
        items.each_with_index do |item, index|
          raise ImportError, "problems[#{index}] must be an object" unless item.is_a?(Hash)

          row = import_row(item, index)
          created = row.new_record?
          row.assign_attributes(item.slice(*EDITABLE_FIELDS).transform_values(&:to_s))
          row.assign_attributes(item.slice(*CUSTOM_FIELDS)) if row.custom?
          changed = row.changed?
          unless row.save
            raise ImportError, "problems[#{index}] (#{row.problem_slug}): #{row.errors.full_messages.to_sentence}"
          end

          counts[created ? "created" : changed ? "updated" : "unchanged"] += 1
        end
      end
      counts
    end

    def import_row(item, index)
      slug = item["slug"].to_s.strip
      if item["source"].to_s == "custom"
        title = item["title"].to_s.strip
        raise ImportError, "problems[#{index}]: a custom problem needs a title" if title.empty?

        existing = PrepProblemNote.custom.find_by(problem_slug: slug) if slug.present?
        existing ||= PrepProblemNote.custom.where("LOWER(title) = ?", title.downcase).order(:id).first
        return existing if existing
        if slug.present? && (PrepProblemNote::RESERVED_SLUGS.include?(slug) || Bank.blind75_problems.key?(slug) || PrepProblemNote.exists?(problem_slug: slug))
          raise ImportError, "problems[#{index}]: slug #{slug} is already taken"
        end

        PrepProblemNote.new(source: "custom", problem_slug: slug.presence || PrepProblemNote.unique_custom_slug(title))
      else
        raise ImportError, "problems[#{index}]: unknown Blind 75 slug #{slug.inspect}" unless Bank.blind75_problems.key?(slug)

        PrepProblemNote.find_or_initialize_by(problem_slug: slug) { |row| row.source = "blind75" }
      end
    end
  end
end
