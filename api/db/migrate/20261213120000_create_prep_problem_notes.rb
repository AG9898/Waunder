class CreatePrepProblemNotes < ActiveRecord::Migration[8.1]
  def change
    # The owner's coding-practice checklist: one row per problem touched. A
    # `blind75` row's slug points into config/assessment_prep/blind75.yml (the
    # problem itself is config); a `custom` row is a problem the owner added
    # and carries its own title/url/difficulty/category.
    create_table :prep_problem_notes do |t|
      t.string :problem_slug, null: false
      t.string :source, null: false, default: "blind75"
      t.string :status, null: false, default: "not_started"
      t.text :notes, null: false, default: ""
      t.text :solution, null: false, default: ""
      t.string :title
      t.string :url
      t.string :difficulty
      t.string :category

      t.timestamps
    end

    add_index :prep_problem_notes, :problem_slug, unique: true
    add_check_constraint :prep_problem_notes, "source IN ('blind75', 'custom')", name: "prep_problem_notes_source_check"
    add_check_constraint :prep_problem_notes, "status IN ('not_started', 'attempted', 'solved', 'review')", name: "prep_problem_notes_status_check"
    add_check_constraint :prep_problem_notes, "difficulty IS NULL OR difficulty IN ('easy', 'medium', 'hard')", name: "prep_problem_notes_difficulty_check"
  end
end
