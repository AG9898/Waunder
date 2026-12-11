module AssessmentPrep
  module RepoTask
    # The coding assistant built into the practice IDE, one OpenRouter call per
    # message. Like the real one it knows only what it is shown: never the task
    # prompt, the hidden tests or the answer notes, so getting useful help means
    # giving it the right context. The owner picks the mode before starting:
    #
    #   read_only  sees the open file (and any selection the owner pastes in) and
    #              answers in chat; it cannot change files.
    #   edit       sees every file in the workspace and may rewrite files; its
    #              edits are applied to the saved working copy and listed in chat.
    class Assistant
      MODES = %w[read_only edit].freeze
      DEFAULT_MODEL = "anthropic/claude-haiku-5.5".freeze
      MODEL_ENV = "PREP_ASSISTANT_MODEL".freeze
      MAX_MESSAGES = 60
      HISTORY_TURNS = 12

      Result = Struct.new(:reply, :edits, :model, keyword_init: true)

      class LimitReached < StandardError; end

      def self.model
        ENV[MODEL_ENV].presence || DEFAULT_MODEL
      end

      def initialize(attempt:, files:, open_file:, message:, client: nil)
        @attempt = attempt
        @files = files
        @open_file = open_file.to_s
        @message = message.to_s.strip
        @client = client
      end

      def mode
        @attempt.layout.first&.fetch("assistant_mode", "read_only")
      end

      def call
        raise LimitReached, "This attempt has used its #{MAX_MESSAGES} assistant messages" if user_turns >= MAX_MESSAGES

        client = @client || OpenrouterClient.new(model: self.class.model)
        parsed = client.complete_json(messages, temperature: 0.2)
        reply = parsed.is_a?(Hash) ? parsed["reply"].to_s : ""
        reply = "(The assistant returned an empty answer.)" if reply.blank?

        Result.new(reply: reply, edits: edits_from(parsed), model: client.model)
      end

      private

      def user_turns
        @attempt.transcript.count { |m| m["role"] == "user" }
      end

      def messages
        history = @attempt.transcript.last(HISTORY_TURNS).map do |m|
          { role: m["role"] == "assistant" ? "assistant" : "user", content: m["text"].to_s }
        end
        [ { role: "system", content: system_prompt }, *history, { role: "user", content: user_content } ]
      end

      def system_prompt
        <<~PROMPT
          You are the AI coding assistant built into an online coding-assessment IDE. The candidate is
          working in a small Python repository (standard library + pytest) and may ask you anything.
          Be accurate, concise and practical, the way a strong senior engineer pairing with them would be.
          You do not know the candidate's task or what is wrong unless they tell you; if a request is
          ambiguous, say what you would need. Never claim to have run code or tests.

          #{mode == 'edit' ? EDIT_RULES : READ_ONLY_RULES}

          Respond with a single JSON object and nothing else:
          #{mode == 'edit' ? '{"reply": "<markdown answer>", "edits": [{"path": "<workspace path>", "content": "<the complete new file>"}]}' : '{"reply": "<markdown answer>"}'}
        PROMPT
      end

      READ_ONLY_RULES = <<~RULES.freeze
        You can see ONLY the file the candidate currently has open (shown below their message). You
        cannot see other files and you cannot edit anything: answer in chat, with code snippets they can
        copy if useful. If you need another file, ask them to open it or paste it.
      RULES

      EDIT_RULES = <<~RULES.freeze
        You can see every file in the workspace (shown below the candidate's message) and you can edit
        files. Only edit when the candidate asks you to change code. To edit, return the COMPLETE new
        content of each file you change in "edits" (never a partial snippet or a diff); leave "edits"
        empty when you are only answering. In "reply", say what you changed and why.
      RULES

      def user_content
        context = if mode == "edit"
          files = @files.sort.map { |path, text| "### #{path}\n```\n#{text}\n```" }.join("\n\n")
          "Workspace files (the candidate has `#{@open_file}` open):\n\n#{files}"
        elsif @files.key?(@open_file)
          "Open file `#{@open_file}`:\n```\n#{@files[@open_file]}\n```"
        else
          "(No file is open.)"
        end
        "#{@message}\n\n---\n#{context}"
      end

      def edits_from(parsed)
        return [] unless mode == "edit" && parsed.is_a?(Hash)

        Array(parsed["edits"]).filter_map do |edit|
          next unless edit.is_a?(Hash)

          normalized = Files.normalize({ edit["path"].to_s => edit["content"] })
          normalized&.first&.then { |path, content| { "path" => path, "content" => content } }
        end
      end
    end
  end
end
