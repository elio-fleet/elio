import { Controller } from "@hotwired/stimulus"
import { t } from "i18n"

// Light / dark theme toggle. The choice is remembered in localStorage
// ("elio-theme"); without one, the OS preference applies, also when it changes
// while the page is open (evening mode). See the inline script of the
// layouts, which sets the class before the first paint.
export default class extends Controller {
  static targets = ["label"]

  connect() {
    this.system = window.matchMedia("(prefers-color-scheme: dark)")
    this.follow = () => {
      if (localStorage.getItem("elio-theme")) return

      document.documentElement.classList.toggle("dark", this.system.matches)
      this.update()
    }
    this.system.addEventListener("change", this.follow)
    this.update()
  }

  disconnect() {
    this.system.removeEventListener("change", this.follow)
  }

  toggle() {
    const dark = !document.documentElement.classList.contains("dark")
    localStorage.setItem("elio-theme", dark ? "dark" : "light")
    document.documentElement.classList.toggle("dark", dark)
    this.update()
  }

  update() {
    const dark = document.documentElement.classList.contains("dark")
    this.element.setAttribute("aria-pressed", dark)
    if (this.hasLabelTarget) this.labelTarget.textContent = t(dark ? "theme.light" : "theme.dark")
  }
}
