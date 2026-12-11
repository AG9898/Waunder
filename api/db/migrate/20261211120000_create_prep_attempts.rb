class CreatePrepAttempts < ActiveRecord::Migration[8.1]
  def change
    create_table :prep_attempts do |t|
      t.string :kind, null: false
      t.string :status, null: false, default: "in_progress"
      t.bigint :seed, null: false
      # The sampled items in order, each with its shuffled option order.
      t.jsonb :layout, null: false, default: []
      t.jsonb :responses, null: false, default: {}
      # Frozen review snapshot written at submit: scores, keys, explanations and the
      # item text as it was, so later bank edits cannot rewrite an old attempt.
      t.jsonb :result, null: false, default: {}
      t.decimal :score, precision: 5, scale: 2
      t.integer :time_limit_seconds
      t.datetime :started_at, null: false
      t.datetime :completed_at
      t.integer :duration_seconds

      t.timestamps
    end

    add_index :prep_attempts, [ :kind, :created_at ]
    add_check_constraint :prep_attempts, "kind IN ('work_simulation', 'work_style')", name: "prep_attempts_kind_check"
    add_check_constraint :prep_attempts, "status IN ('in_progress', 'completed')", name: "prep_attempts_status_check"
  end
end
