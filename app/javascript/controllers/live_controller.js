import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

// Keeps the page up to date without reloading it: asks LiveController what
// changed (counts of the sidebar, rows of the fleet list, runs that ended)
// and applies the Turbo Streams it answers. The server says when to ask
// again. Nothing is asked by a hidden tab, after a sign-out, or when `off`
// (system tests). On one element kept across the pages (data-turbo-permanent).
export default class extends Controller {
  static values = { url: String, at: Number, off: Boolean, delay: { type: Number, default: 4 } }

  connect() {
    if (this.offValue) return

    this.at ??= this.atValue // the time of the server, then the one it answers
    this.failures = 0
    this.shown = () => { if (!document.hidden) this.plan(0) }
    // An action was just sent: its effect is worth asking for at once.
    this.submitted = (event) => { if (event.detail.success && event.target.method !== "get") this.plan(1) }
    document.addEventListener("visibilitychange", this.shown)
    document.addEventListener("turbo:submit-end", this.submitted)
    this.plan(this.delayValue)
  }

  disconnect() {
    clearTimeout(this.timeout)
    this.request?.abort()
    document.removeEventListener("visibilitychange", this.shown)
    document.removeEventListener("turbo:submit-end", this.submitted)
  }

  plan(seconds) {
    clearTimeout(this.timeout)
    this.timeout = setTimeout(() => this.ask(), seconds * 1000)
  }

  async ask() {
    if (document.hidden) return

    this.request?.abort()
    this.request = new AbortController()
    try {
      const response = await fetch(`${this.urlValue}?${this.question()}`, { headers: { Accept: "application/json" }, redirect: "manual", signal: this.request.signal })
      if (response.type === "opaqueredirect" || response.status === 401) return // signed out: the next click says it

      if (!response.ok) throw new Error(response.status)

      const answer = await response.json()
      this.at = answer.at
      this.counts = answer.counts
      this.failures = 0
      if (answer.streams) Turbo.renderStreamMessage(answer.streams)
      this.plan(answer.next)
    } catch (error) {
      if (error.name === "AbortError") return

      this.failures += 1
      this.plan(Math.min(30 * this.failures, 300))
    }
  }

  question() {
    const rows = [...document.querySelectorAll("[data-live-server]")].filter((row) => !this.busy(row))
    const question = new URLSearchParams({ since: this.at, counts: this.counts || "" })
    if (rows.length > 0) {
      question.set("servers", rows.map((row) => row.dataset.liveServer).join(","))
      question.set("view", rows[0].tagName === "TR" ? "list" : "grid")
    }
    const run = document.querySelector("[data-live-run]")?.dataset.liveRun
    if (run) question.set("run", run)
    return question
  }

  // Not under the reader's hands: a ticked row, or one that holds the focus.
  busy(row) {
    return row.contains(document.activeElement) || row.querySelector("input:checked") !== null
  }
}
