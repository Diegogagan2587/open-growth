import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { autoOpen: Boolean }

  connect() {
    if (this.autoOpenValue) this.open()
  }

  open() {
    this.dialog.showModal()
  }

  close() {
    this.dialog.close()
  }

  get dialog() {
    return this.autoOpenValue ? this.element : this.element.querySelector("dialog")
  }
}
