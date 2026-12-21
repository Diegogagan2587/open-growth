import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["type", "source", "sourceLabel", "categoryFields", "category", "destinationFields", "destination", "commitmentFields", "commitment"]

  connect() {
    this.toggle()
  }

  toggle() {
    const transfer = this.typeTarget.value === "transfer"

    this.destinationFieldsTarget.classList.toggle("hidden", !transfer)
    this.commitmentFieldsTarget.classList.toggle("hidden", !transfer)
    this.commitmentFieldsTarget.classList.toggle("flex", transfer)
    this.categoryFieldsTarget.classList.toggle("hidden", transfer)
    this.setAvailable(this.destinationTarget, transfer)
    this.setAvailable(this.categoryTarget, !transfer)
    this.commitmentTarget.disabled = !transfer
    this.sourceLabelTarget.textContent = transfer ? "Origin account" : "Source account"

    this.sourceTarget.querySelectorAll("option[value^='liability:']").forEach((option) => {
      option.disabled = transfer
      option.hidden = transfer
    })
    if (transfer && this.sourceTarget.value.startsWith("liability:")) {
      this.sourceTarget.value = ""
      const input = this.sourceTarget.parentElement.querySelector('[data-searchable-select-target="input"]')
      if (input) input.value = ""
    }
  }

  setAvailable(select, available) {
    select.disabled = !available
    select.required = available
    const input = select.parentElement.querySelector('[data-searchable-select-target="input"]')
    if (!input) return

    input.disabled = !available
    input.required = available
    input.setCustomValidity(available && !select.value ? "Please select an option." : "")
  }
}
