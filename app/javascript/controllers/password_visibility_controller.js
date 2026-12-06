import { Controller } from "@hotwired/stimulus"

// Connects to data-controller="password-visibility"
export default class extends Controller {
  static targets = ["input", "button", "showText", "hideText"]

  connect() {
    this.buttonTarget.hidden = false
  }

  clear() {
    this.inputTarget.value = ""
    this.setVisible(false)
  }

  toggle() {
    this.setVisible(this.inputTarget.type === "password")
  }

  setVisible(visible) {
    this.inputTarget.type = visible ? "text" : "password"
    this.buttonTarget.setAttribute("aria-pressed", String(visible))
    this.showTextTarget.hidden = visible
    this.hideTextTarget.hidden = !visible
  }
}
