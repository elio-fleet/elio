import { Controller } from "@hotwired/stimulus"

// Sends the date of the chosen file with it: some feeds do not say when they
// were made, and an old file must not pass for a new one.
export default class extends Controller {
  static targets = ["file", "date"]

  update() {
    this.dateTarget.value = this.fileTarget.files[0]?.lastModified || ""
  }
}
