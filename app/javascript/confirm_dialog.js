import { t } from "i18n"

// Replaces the browser's confirm() for data-turbo-confirm with the app's
// <dialog id="confirm-dialog">. The accept button's label and colour come from
// data-confirm-label / data-confirm-variant ("danger") on the submitter or form;
// with data-confirm-name, that name must be typed first.
export function confirmDialog(message, form, submitter) {
  const dialog = document.getElementById("confirm-dialog")
  if (!dialog) return Promise.resolve(window.confirm(message))

  const option = (name) => submitter?.dataset[name] || form?.dataset[name]
  const accept = dialog.querySelector("[data-confirm-accept]")
  dialog.querySelector("[data-confirm-message]").textContent = message
  accept.textContent = option("confirmLabel") || t("confirm.accept")
  accept.dataset.variant = option("confirmVariant") || "primary"

  const name = option("confirmName")
  const typed = dialog.querySelector("[data-confirm-typed]")
  const input = typed.querySelector("input")
  typed.hidden = !name
  typed.querySelector("[data-confirm-expected]").textContent = name || ""
  input.value = ""
  const matches = () => !name || input.value.trim().toLowerCase() === name.trim().toLowerCase()
  accept.disabled = !matches()
  input.oninput = () => { accept.disabled = !matches() }
  // Enter would press the first button of the form, which is "Cancel".
  input.onkeydown = (event) => {
    if (event.key !== "Enter") return

    event.preventDefault()
    if (matches()) accept.click()
  }

  const opening = ++openings
  dialog.returnValue = ""
  dialog.showModal()
  if (name) input.focus()
  // Enter pressed too fast must not delete: "Cancel" first for what cannot be undone.
  else if (accept.dataset.variant === "danger") dialog.querySelector("[data-confirm-cancel]").focus()
  else accept.focus()

  // The browser fires "close" after the dialog is closed, as a separate task:
  // when a confirmation is opened right after another one was answered, that
  // late event must not answer the new one. Each opening answers only once,
  // to the close of its own opening (a newer opening answers the older "no").
  return new Promise((resolve) => {
    const onClose = () => {
      if (opening === openings && dialog.open) return
      dialog.removeEventListener("close", onClose)
      resolve(opening === openings && dialog.returnValue === "confirm")
    }
    dialog.addEventListener("close", onClose)
  })
}

let openings = 0

// Clicking the backdrop (outside the panel) cancels.
document.addEventListener("click", (event) => {
  if (event.target.id === "confirm-dialog") event.target.close("cancel")
})
