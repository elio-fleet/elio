import { Controller } from "@hotwired/stimulus"

// A menu that scrolls sideways on a phone (the settings): the current page is
// brought into view, without moving the page itself.
export default class extends Controller {
  connect() {
    const current = this.element.querySelector("[aria-current=page]")
    if (current) this.element.scrollLeft = current.offsetLeft - this.element.offsetLeft - (this.element.clientWidth - current.offsetWidth) / 2
  }
}
