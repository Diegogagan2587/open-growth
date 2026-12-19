import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["tab", "panel"]
  static values = { activeTab: String }

  connect() {
    // The financial modal can come from a cached response rendered on another date.
    const now = new Date()
    const month = String(now.getMonth() + 1).padStart(2, "0")
    const day = String(now.getDate()).padStart(2, "0")
    const today = `${now.getFullYear()}-${month}-${day}`

    this.element.querySelectorAll("input[type='date']").forEach(field => {
      if (field.value === field.defaultValue) {
        field.defaultValue = today
        field.value = today
      }
    })

    // Show first tab by default
    this.selectTab(this.tabTargets[0])
  }

  selectTab(tab) {
    const tabElement = tab?.currentTarget || tab

    // Hide all panels
    this.panelTargets.forEach((panel) => {
      panel.classList.add("hidden")
    })

    // Deactivate all tabs
    this.tabTargets.forEach((t) => {
      t.setAttribute("aria-selected", "false")
    })

    // Activate clicked tab
    tabElement.setAttribute("aria-selected", "true")

    // Show corresponding panel
    const panelId = tabElement.dataset.panel
    const panel = this.panelTargets.find((p) => p.id === panelId)
    if (panel) {
      panel.classList.remove("hidden")
      panel.querySelector("[data-quick-add-autofocus]")?.focus({ preventScroll: true })
    }
  }
}
