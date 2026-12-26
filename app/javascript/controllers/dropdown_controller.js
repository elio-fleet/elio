import { Controller } from "@hotwired/stimulus"

// A menu built on <details>: the <summary> is the button, the items are the
// [role=menuitem] elements of the panel. Closes on a click outside, on Escape
// (focus goes back to the button) and after an item is chosen; the arrow keys
// move between items. In a block that scrolls (a wide table, a dialog), which
// would cut the panel, it is placed on the window, above the button when there
// is no room below, and closes when something scrolls.
export default class extends Controller {
  connect() {
    this.closeOnOutsideClick = (event) => {
      if (this.element.open && !this.element.contains(event.target)) this.close()
    }
    document.addEventListener("click", this.closeOnOutsideClick)
    this.closeOnScroll = (event) => {
      if (this.element.open && !this.panel.contains(event.target)) this.close()
    }
  }

  disconnect() {
    document.removeEventListener("click", this.closeOnOutsideClick)
    window.removeEventListener("scroll", this.closeOnScroll, true)
  }

  get panel() {
    return this.element.querySelector("[role=menu]")
  }

  // On "toggle": places the panel on the window when an ancestor would cut it.
  place() {
    window.removeEventListener("scroll", this.closeOnScroll, true)
    const panel = this.panel
    panel.removeAttribute("style")
    if (!this.element.open || !this.clipped()) return

    const button = this.element.querySelector("summary").getBoundingClientRect()
    const { width, height } = panel.getBoundingClientRect()
    const below = button.bottom + 4
    const top = below + height > window.innerHeight ? Math.max(4, button.top - height - 4) : below
    Object.assign(panel.style, { position: "fixed", margin: "0", right: "auto", left: `${Math.max(4, button.right - width)}px`, top: `${top}px` })
    window.addEventListener("scroll", this.closeOnScroll, true)
  }

  clipped() {
    for (let parent = this.element.parentElement; parent && parent !== document.body; parent = parent.parentElement) {
      if (getComputedStyle(parent).overflowY !== "visible") return true
    }
    return false
  }

  get items() {
    return [...this.element.querySelectorAll("[role=menuitem]")].filter((item) => !item.disabled)
  }

  keydown(event) {
    const items = this.items
    const index = items.indexOf(document.activeElement)
    switch (event.key) {
      case "Escape":
        if (!this.element.open) return
        event.preventDefault()
        this.close()
        this.element.querySelector("summary").focus()
        break
      case "ArrowDown":
        event.preventDefault()
        this.element.open = true
        items[(index + 1) % items.length]?.focus()
        break
      case "ArrowUp":
        event.preventDefault()
        this.element.open = true
        items[index < 0 ? items.length - 1 : (index - 1 + items.length) % items.length]?.focus()
        break
      case "Home":
      case "End":
        if (index < 0) return
        event.preventDefault()
        items[event.key === "Home" ? 0 : items.length - 1]?.focus()
        break
    }
  }

  // After a choice (link followed, form submitted): closed once the click
  // has done its work, so a button_to still submits its form.
  chosen(event) {
    if (event.target.closest("[role=menuitem]")) setTimeout(() => this.close())
  }

  close() {
    this.element.open = false
  }
}
