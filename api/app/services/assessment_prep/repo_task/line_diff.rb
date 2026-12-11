module AssessmentPrep
  module RepoTask
    # A small unified line diff (LCS over lines, a few lines of context) for the
    # review: what the owner changed, and what the reference fix changes. The
    # repositories are a few hundred lines per file, so the quadratic table is
    # cheap; a file past MAX_CELLS is reported as replaced wholesale instead.
    module LineDiff
      CONTEXT = 2
      MAX_CELLS = 1_500_000

      module_function

      # [{ "path", "status" (added|removed|modified), "diff", "added", "removed" }]
      def files(before, after)
        (before.keys | after.keys).sort.filter_map do |path|
          old_text = before[path]
          new_text = after[path]
          next if old_text == new_text

          lines = unified(old_text.to_s, new_text.to_s)
          status = if old_text.nil? then "added" elsif new_text.nil? then "removed" else "modified" end
          {
            "path" => path,
            "status" => status,
            "added" => lines.count { |l| l.start_with?("+") },
            "removed" => lines.count { |l| l.start_with?("-") },
            "diff" => lines.join("\n")
          }
        end
      end

      def unified(old_text, new_text)
        a = old_text.lines.map(&:chomp)
        b = new_text.lines.map(&:chomp)
        ops = a.size * b.size > MAX_CELLS ? a.map { |l| [ "-", l ] } + b.map { |l| [ "+", l ] } : script(a, b)
        hunks(ops)
      end

      # Edit script as [[" "|"-"|"+", line, old_no, new_no], ...].
      def script(a, b)
        n = a.size
        m = b.size
        table = Array.new(n + 1) { Array.new(m + 1, 0) }
        (n - 1).downto(0) do |i|
          (m - 1).downto(0) do |j|
            table[i][j] = a[i] == b[j] ? table[i + 1][j + 1] + 1 : [ table[i + 1][j], table[i][j + 1] ].max
          end
        end

        ops = []
        i = j = 0
        while i < n && j < m
          if a[i] == b[j]
            ops << [ " ", a[i] ]
            i += 1
            j += 1
          elsif table[i + 1][j] >= table[i][j + 1]
            ops << [ "-", a[i] ]
            i += 1
          else
            ops << [ "+", b[j] ]
            j += 1
          end
        end
        ops.concat(a[i..].map { |l| [ "-", l ] }).concat(b[j..].map { |l| [ "+", l ] })
      end

      def hunks(ops)
        changed = ops.each_index.reject { |k| ops[k][0] == " " }
        return [] if changed.empty?

        keep = changed.flat_map { |k| ((k - CONTEXT)..(k + CONTEXT)).to_a }.select { |k| k >= 0 && k < ops.size }.uniq.sort
        out = []
        previous = nil
        old_no = new_no = 0
        line_numbers = ops.map do |op, _|
          old_no += 1 unless op == "+"
          new_no += 1 unless op == "-"
          [ old_no, new_no ]
        end

        keep.each do |k|
          if previous.nil? || k != previous + 1
            o, n = line_numbers[k]
            out << "@@ -#{o} +#{n} @@"
          end
          out << "#{ops[k][0]}#{ops[k][1]}"
          previous = k
        end
        out
      end
    end
  end
end
