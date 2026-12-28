import { Controller } from "@hotwired/stimulus"

// Copies the source's value to the clipboard and briefly confirms it.
export default class extends Controller {
  static targets = ["source", "idle", "copied"]

  async copy() {
    if (!(await this.write(this.sourceTarget.value ?? this.sourceTarget.textContent))) return

    this.idleTarget.hidden = true
    this.copiedTarget.hidden = false
    clearTimeout(this.timeout)
    this.timeout = setTimeout(() => {
      this.idleTarget.hidden = false
      this.copiedTarget.hidden = true
    }, 2000)
  }

  // navigator.clipboard exists only over HTTPS (and on localhost): an Elio
  // served over HTTP on a local network copies the old way.
  async write(text) {
    if (!navigator.clipboard) return this.writeFromSelection(text)

    try {
      await navigator.clipboard.writeText(text)
      return true
    } catch {
      return this.writeFromSelection(text)
    }
  }

  // The field is added next to the button: in an open dialog, nothing outside
  // the dialog can be selected.
  writeFromSelection(text) {
    const focused = document.activeElement
    const field = document.createElement("textarea")
    field.value = text
    field.readOnly = true
    field.className = "sr-only"
    this.element.append(field)
    field.select()
    const copied = document.execCommand("copy")
    field.remove()
    focused?.focus({ preventScroll: true })
    return copied
  }
}
