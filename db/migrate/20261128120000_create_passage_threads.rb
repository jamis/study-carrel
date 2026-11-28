# Threads: verses that make one point, with a note on them together (see docs/plans/threads.md).
#
# add_reference with a foreign key makes SQLite rebuild notes. Rails turns foreign keys off for that, but SQLite ignores
# the pragma inside a transaction, so dropping the old table would fire every on-delete cascade and nullify that points
# at notes (note_labels, labels.example_note_id) and empty them. Outside the migration's transaction the pragma holds,
# and the rebuild has a transaction of its own.
class CreatePassageThreads < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    create_table :passage_threads do |t|
      t.references :focus, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.datetime :closed_at
      t.timestamps
    end
    add_index :passage_threads, :focus_id, unique: true, where: "closed_at IS NULL", name: "index_passage_threads_one_open_per_focus"

    create_table :passage_thread_units do |t|
      t.references :passage_thread, null: false, foreign_key: { on_delete: :cascade }
      t.references :unit, null: false, foreign_key: { on_delete: :cascade }
      t.timestamps
    end
    add_index :passage_thread_units, %i[passage_thread_id unit_id], unique: true

    add_reference :notes, :passage_thread, null: true, index: { unique: true }, foreign_key: { on_delete: :cascade }
  end
end
