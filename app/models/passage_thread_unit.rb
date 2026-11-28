# One verse in a thread.
class PassageThreadUnit < ApplicationRecord
  belongs_to :passage_thread
  belongs_to :unit
end
