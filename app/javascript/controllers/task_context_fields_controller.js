import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["input"]

  add({ target }) {
    if (!target.value) return

    const items = this.inputTarget.value.split(",").map(value => value.trim()).filter(Boolean)
    if (!items.some(value => value.toLowerCase() === target.value)) {
      items.push(target.value)
      this.inputTarget.value = items.join(", ")
    }
    target.value = ""
    this.inputTarget.focus()
  }
}
