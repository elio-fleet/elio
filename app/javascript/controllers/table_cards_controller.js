import { Controller } from "@hotwired/stimulus"

// On a phone a list table is shown as cards (.table-cards): each cell needs
// the title of its column. Copied from the header here, also for the rows
// that arrive later (Turbo Streams), rather than repeated in every template.
export default class extends Controller {
  connect() {
    this.label()
    this.observer = new MutationObserver(() => this.label())
    this.element.querySelectorAll("tbody").forEach((body) => this.observer.observe(body, { childList: true }))
  }

  disconnect() {
    this.observer.disconnect()
  }

  label() {
    const titles = [...this.element.querySelectorAll("thead th")].map((cell) => cell.querySelector(".sr-only, button, input") ? "" : cell.textContent.trim())
    this.element.querySelectorAll("tbody > tr").forEach((row) => {
      if (row.cells.length !== titles.length) return

      const main = this.titleCell(row)
      ;[...row.cells].forEach((cell, index) => {
        cell.dataset.label = titles[index]
        cell.classList.toggle("table-card-title", cell === main)
        cell.classList.toggle("table-card-empty", !cell.textContent.trim() && !cell.querySelector("svg, img, input, button, select"))
      })
    })
  }

  // The title of the card: the cell marked by the template, else the first with a text in bold or a link.
  titleCell(row) {
    return [...row.cells].find((cell) => cell.querySelector("a.font-medium, .font-medium, .font-semibold")) || row.cells[0]
  }
}
