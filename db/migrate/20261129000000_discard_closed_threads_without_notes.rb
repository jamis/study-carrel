# A thread now lasts only with a note. Those closed without one go (their verses with them, on delete cascade); open
# ones are left to the hourly sweep.
class DiscardClosedThreadsWithoutNotes < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL
      DELETE FROM passage_threads
      WHERE closed_at IS NOT NULL
        AND id NOT IN (SELECT passage_thread_id FROM notes WHERE passage_thread_id IS NOT NULL)
    SQL
  end

  def down
  end
end
