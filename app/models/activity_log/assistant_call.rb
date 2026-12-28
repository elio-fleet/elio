# One question an AI assistant asked Elio (/mcp): who, with which token, which
# tool (or prompt) and parameters, and how it ended. Never the answer, only its size.
# Written by Assistant::CallLog, read in Settings → AI assistant → Calls.
class AssistantCall < ApplicationRecord
  # ok; refused: the tool told the assistant why (an unknown server…); error: a fault of Elio.
  OUTCOMES = %w[ok refused error].freeze

  belongs_to :user, optional: true

  validates :outcome, inclusion: { in: OUTCOMES }

  scope :recent, -> { order(created_at: :desc, id: :desc) }

  # server: Web, port: 443
  def arguments_text = arguments.map { |name, value| "#{name}: #{value}" }.join(", ")
end
