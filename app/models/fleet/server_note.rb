# A note left on a server by a user (any role), written in Markdown and shown
# on the server's Notes tab. Rendered to HTML then sanitized (Markdown#html):
# no raw HTML, no images, links open without a referrer.
class ServerNote < ApplicationRecord
  MAX_LENGTH = 10_000

  belongs_to :server
  belongs_to :user, optional: true
  # The event it explains, if any. `about` keeps its text for when the journal forgets it.
  belongs_to :activity, optional: true

  normalizes :body, with: ->(body) { body.to_s.strip }
  validates :body, presence: true, length: { maximum: MAX_LENGTH }

  validate { errors.add(:activity, :invalid) if activity && activity.server_id != server_id }
  before_create { self.about = activity.summary if activity }

  scope :recent, -> { order(created_at: :desc, id: :desc) }
  # Shown at the top of every tab of the server, the last pinned first.
  scope :pinned, -> { where.not(pinned_at: nil).order(pinned_at: :desc, id: :desc) }

  # Text search of the server's journal (JournalSearch): the Markdown and the author.
  def self.search(text) = left_joins(:user).where("server_notes.body ILIKE :q OR users.email ILIKE :q", q: JournalSearch.like(text))

  def html = Markdown.html(body)

  # What it is about, in the reader's language while the event is there.
  def subject = activity&.summary || about

  # Plain text, one line (activities, notifications).
  def excerpt(length = 120) = Markdown.text(body).squish.truncate(length)

  def editable_by?(viewer) = viewer.present? && user_id == viewer.id

  def deletable_by?(viewer) = editable_by?(viewer) || viewer&.role == "admin"

  # Pinned or unpinned by whoever may delete it (its author, an admin).
  def pinnable_by?(viewer) = deletable_by?(viewer)

  def pinned? = pinned_at.present?

  # Pinning is not an edit: the note keeps its updated_at (edited?).
  def pin! = update_columns(pinned_at: Time.current)

  def unpin! = update_columns(pinned_at: nil)

  def edited? = updated_at != created_at

  def author_name = user&.email || I18n.t("server_notes.deleted_user")
end
