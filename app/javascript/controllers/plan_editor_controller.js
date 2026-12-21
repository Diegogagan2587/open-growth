import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  open(event) {
    if (event.defaultPrevented || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return

    const link = event.currentTarget
    this.returnId = link.id
    this.frame.replaceChildren()
    this.loading.hidden = false
    this.dialog.showModal()
  }

  loaded(event) {
    if (event.target !== this.frame) return

    this.loading.hidden = true
    const firstField = this.frame.querySelector("[autofocus]") || this.frame.querySelector("h1[tabindex]")
    requestAnimationFrame(() => {
      if (this.dialog.open) firstField?.focus()
    })
  }

  complete(event) {
    if (event.target.getAttribute("target") !== this.frame.id) return

    const render = event.detail.render
    event.detail.render = async (stream) => {
      await render(stream)
      this.close()
    }
  }

  cancel(event) {
    if (event.currentTarget !== this.dialog) return

    event.preventDefault()
    this.close()
  }

  close() {
    if (!this.dialog.open) return

    this.dialog.close()
    this.frame.removeAttribute("src")
    this.frame.replaceChildren()
    const returnId = this.returnId
    requestAnimationFrame(() => {
      if (!this.dialog.open) document.getElementById(returnId)?.focus({ preventScroll: true })
    })
  }

  get dialog() { return this.element.querySelector("#plan-editor-dialog") }
  get frame() { return this.element.querySelector("#plan-editor") }
  get loading() { return this.element.querySelector("#plan-editor-loading") }
}
