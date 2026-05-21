class Analysis < ApplicationRecord
  has_one_attached :file

  validates :kind, presence: true
  validates :status, presence: true

  enum :status, {
    pending: "pending",
    processing: "processing",
    completed: "completed",
    failed: "failed"
  }
end
