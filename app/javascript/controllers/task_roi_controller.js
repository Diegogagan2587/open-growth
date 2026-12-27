import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["benefit", "effort", "score"]

  refresh() {
    const benefit = Number(this.benefitTarget.value)
    const effort = Number(this.effortTarget.value)
    this.scoreTarget.value = benefit && effort
      ? new Intl.NumberFormat(document.documentElement.lang || "en", { minimumFractionDigits: 2, maximumFractionDigits: 2 }).format(benefit / effort)
      : "—"
  }
}
