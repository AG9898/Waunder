class CreateScheduledTasks < ActiveRecord::Migration[8.1]
  def change
    create_table :scheduled_tasks do |t|
      t.string :name, null: false
      t.datetime :last_run_at

      t.timestamps
    end

    add_index :scheduled_tasks, :name, unique: true
  end
end
