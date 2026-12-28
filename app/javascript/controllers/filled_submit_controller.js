import { Controller } from "@hotwired/stimulus"

// Submits a sign in form once a password manager has filled all its fields:
// not all of them do it themselves, and the sign in has two pages (password,
// then code). Never when:
// - a field was typed or pasted by hand: the person submits;
// - the browser filled the password by itself (:autofill): it does so as soon
//   as the page opens, and signing out would sign in again;
// - the last attempt was refused (`enabled` false): trying again and again
//   would lock the account;
// - the person has just signed out (`enabled` false): some managers fill the
//   page as soon as it opens too.
export default class extends Controller {
  static targets = ["field"]
  static values = { enabled: { type: Boolean, default: true } }

  // Leaves the password manager the time to submit by itself.
  static DELAY = 250

  connect() {
    this.byHand = new Set()
  }

  disconnect() {
    clearTimeout(this.timeout)
  }

  // Only real keystrokes: the managers send synthetic ones (isTrusted false).
  typed(event) {
    if (event.isTrusted && (event.type === "paste" || (event.key?.length === 1 && !event.ctrlKey && !event.metaKey))) this.byHand.add(event.currentTarget)
  }

  filled({ currentTarget: field }) {
    if (field.value === "") this.byHand.delete(field)
    clearTimeout(this.timeout)
    if (this.enabledValue && !this.submitted) this.timeout = setTimeout(() => this.submitWhenReady(), this.constructor.DELAY)
  }

  // The form is on its way, whoever submitted it.
  sent() {
    this.submitted = true
    clearTimeout(this.timeout)
  }

  submitWhenReady() {
    if (this.submitted || !this.fieldTargets.every((field) => this.ready(field))) return

    this.element.requestSubmit()
  }

  ready(field) {
    if (this.byHand.has(field) || !field.value || !field.checkValidity()) return false

    // A code the browser proposes is always chosen by the person.
    return field.autocomplete === "one-time-code" ? /^\d{6}$/.test(field.value.replace(/\s/g, "")) : !field.matches(":autofill")
  }
}
