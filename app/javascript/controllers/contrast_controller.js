import { Controller } from "@hotwired/stimulus"

// The contrast of the interface in this browser (My account): as the system
// asks ("auto"), more, or normal. Remembered in localStorage ("elio-contrast")
// like the theme; the inline script of the layouts applies it before the
// first paint.
export default class extends Controller {
  connect() {
    this.element.value = localStorage.getItem("elio-contrast") || "auto"
  }

  change() {
    const choice = this.element.value
    if (choice === "auto") localStorage.removeItem("elio-contrast")
    else localStorage.setItem("elio-contrast", choice)
    const more = choice === "more" || (choice === "auto" && window.matchMedia("(prefers-contrast: more)").matches)
    document.documentElement.classList.toggle("contrast", more)
  }
}
