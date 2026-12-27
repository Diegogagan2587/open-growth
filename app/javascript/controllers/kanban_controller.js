import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["column", "card", "count", "saveError"]
  static values = { customColumns: Boolean, manualOrderUrl: String }

  connect() {
    this.draggedCard = null
    this.mobileQuery = window.matchMedia("(max-width: 639px)")
    this.handleMobileChange = () => {
      if (this.mobileQuery.matches) requestAnimationFrame(() => this.centerColumn(this.focusedColumn || this.mostPopulatedColumn()))
    }
    this.mobileQuery.addEventListener("change", this.handleMobileChange)
    if (this.mobileQuery.matches) requestAnimationFrame(this.handleMobileChange)
  }

  disconnect() {
    this.mobileQuery.removeEventListener("change", this.handleMobileChange)
    clearTimeout(this.focusTimer)
    if (this.draggedCard) this.dragEnd()
  }

  dragStart(event) {
    if (this.savingOrder) {
      event.preventDefault()
      return
    }
    this.draggedCard = event.currentTarget
    clearTimeout(this.focusTimer)
    this.previousScrollBehavior = this.element.style.scrollBehavior
    this.previousScrollSnapType = this.element.style.scrollSnapType
    this.element.style.scrollBehavior = "auto"
    this.element.style.scrollSnapType = "none"
    this.originalContainer = this.draggedCard.parentElement
    this.originalNextSibling = this.draggedCard.nextElementSibling
    this.trackDragPointer(event)
    event.dataTransfer.effectAllowed = "move"
    event.dataTransfer.setData("text/plain", this.draggedCard.dataset.taskId)
    const rect = this.draggedCard.getBoundingClientRect()
    const preview = this.draggedCard.cloneNode(true)
    Object.assign(preview.style, { position: "fixed", top: "-1000px", left: "-1000px", width: `${rect.width}px`, transform: "rotate(2deg)", boxShadow: "0 12px 28px rgb(0 0 0 / 20%)", pointerEvents: "none" })
    document.body.appendChild(preview)
    event.dataTransfer.setDragImage(preview, event.clientX - rect.left, event.clientY - rect.top)
    requestAnimationFrame(() => preview.remove())
    this.lastScrollTime = null
    this.scrollFrame = requestAnimationFrame(this.autoScroll)
  }

  dragEnd() {
    if (!this.draggedCard) return

    cancelAnimationFrame(this.scrollFrame)
    this.scrollFrame = null
    this.element.style.scrollBehavior = this.previousScrollBehavior
    this.element.style.scrollSnapType = this.previousScrollSnapType
    this.placeholder?.remove()
    this.placeholder = null
    this.draggedCard = null

    if (this.mobileQuery.matches && this.droppedColumn) this.centerColumn(this.droppedColumn)
    this.droppedColumn = null
  }

  trackDragPointer(event) {
    if (!this.draggedCard) return

    this.pointerX = event.clientX
    this.pointerY = event.clientY
  }

  dragOver(event) {
    event.preventDefault()
    event.dataTransfer.dropEffect = "move"
    if (!this.draggedCard) return

    const container = event.currentTarget.querySelector("[data-kanban-cards]")
    this.focusedColumn = event.currentTarget
    const target = event.target.closest('[data-kanban-target="card"]')
    if (!container) return

    if (!this.placeholder) {
      this.placeholder = document.createElement("div")
      this.placeholder.className = "h-1 rounded-full bg-primary shadow-[0_0_0_2px_hsl(var(--primary)/.15)] transition-all duration-150"
      this.placeholder.setAttribute("aria-hidden", "true")
    }

    if (target && target !== this.draggedCard && target.parentElement === container) {
      const before = event.clientY < target.getBoundingClientRect().top + target.offsetHeight / 2
      const anchor = before ? target : target.nextElementSibling
      if (anchor !== this.placeholder) container.insertBefore(this.placeholder, anchor)
    } else if (!target && (this.placeholder.parentElement !== container || this.placeholder.nextElementSibling)) {
      container.appendChild(this.placeholder)
    }
  }

  rememberCenteredColumn() {
    if (!this.mobileQuery.matches || this.draggedCard) return
    clearTimeout(this.focusTimer)
    this.focusTimer = setTimeout(() => {
      const center = this.element.getBoundingClientRect().left + this.element.clientWidth / 2
      this.focusedColumn = this.columnTargets.reduce((closest, column) => {
        const bounds = column.getBoundingClientRect()
        const distance = Math.abs(bounds.left + bounds.width / 2 - center)
        const closestBounds = closest.getBoundingClientRect()
        return distance < Math.abs(closestBounds.left + closestBounds.width / 2 - center) ? column : closest
      })
    }, 120)
  }

  mostPopulatedColumn() {
    return this.columnTargets.reduce((most, column) => column.querySelectorAll('[data-kanban-target="card"]').length > most.querySelectorAll('[data-kanban-target="card"]').length ? column : most)
  }

  centerColumn(column) {
    if (!column) return
    const boardBounds = this.element.getBoundingClientRect()
    const columnBounds = column.getBoundingClientRect()
    this.element.scrollTo({ left: this.element.scrollLeft + columnBounds.left + columnBounds.width / 2 - (boardBounds.left + this.element.clientWidth / 2), behavior: "smooth" })
  }

  autoScroll = (time) => {
    if (!this.draggedCard) return
    const bounds = this.element.getBoundingClientRect()
    const elapsed = this.lastScrollTime ? time - this.lastScrollTime : 16
    const mobile = this.mobileQuery.matches

    if (this.pointerY >= bounds.top && this.pointerY <= bounds.bottom) {
      const edgeSize = mobile ? 32 : Math.min(240, this.element.clientWidth * 0.2)
      const speed = this.edgeScrollSpeed(this.pointerX, bounds.left, bounds.right, edgeSize)
      if (speed) this.element.scrollLeft += speed * elapsed / 1000
    }

    if (mobile) {
      const speed = this.edgeScrollSpeed(this.pointerY, 0, window.innerHeight, 72)
      if (speed) window.scrollBy({ top: speed * elapsed / 1000, behavior: "instant" })
    }

    this.lastScrollTime = time
    this.scrollFrame = requestAnimationFrame(this.autoScroll)
  }

  edgeScrollSpeed(position, start, end, edgeSize) {
    const startDistance = position - start
    const endDistance = end - position
    const distance = Math.min(startDistance, endDistance)
    if (distance >= edgeSize) return 0

    const direction = startDistance < endDistance ? -1 : 1
    return direction * (220 + 880 * (1 - Math.max(0, distance) / edgeSize))
  }

  drop(event) {
    event.preventDefault()
    const column = event.currentTarget
    const columnKey = column.dataset.columnKey
    if (!this.draggedCard || !columnKey) return

    const cardsContainer = column.querySelector("[data-kanban-cards]")
    const previousContainer = this.draggedCard.parentElement
    if (!cardsContainer) return

    const previousKey = previousContainer.closest("[data-kanban-target='column']")?.dataset.columnKey
    if (!this.manualOrderUrlValue && previousKey === columnKey) return

    const originalContainer = this.originalContainer
    const originalNextSibling = this.originalNextSibling
    if (this.placeholder?.parentElement === cardsContainer) cardsContainer.insertBefore(this.draggedCard, this.placeholder)
    else if (cardsContainer !== previousContainer) cardsContainer.appendChild(this.draggedCard)
    this.placeholder?.remove()
    this.placeholder = null

    this.updateCounts()
    if (previousKey !== columnKey) this.droppedColumn = column
    if (this.manualOrderUrlValue) {
      if (cardsContainer !== originalContainer || this.draggedCard.nextElementSibling !== originalNextSibling) {
        this.persistPlacement(this.draggedCard, columnKey, originalContainer, originalNextSibling)
      }
    } else {
      this.persistMove(this.draggedCard, columnKey, originalContainer, originalNextSibling)
    }
  }

  reorder(event) {
    if (this.savingOrder || this.draggedCard) return

    const button = event.currentTarget
    const card = button.closest('[data-kanban-target="card"]')
    const container = card.parentElement
    const next = card.nextElementSibling
    const up = event.params.direction === "up"
    const neighbor = up ? card.previousElementSibling : next
    if (!neighbor) return

    container.insertBefore(card, up ? neighbor : neighbor.nextElementSibling)
    button.focus({ preventScroll: true })
    const columnKey = container.closest('[data-kanban-target="column"]').dataset.columnKey
    this.persistPlacement(card, columnKey, container, next)
  }

  updateCounts() {
    this.columnTargets.forEach((column) => {
      const columnKey = column.dataset.columnKey
      const countTarget = this.countTargets.find((el) => el.dataset.columnKey === columnKey)
      if (!countTarget) return
      const cards = column.querySelectorAll('[data-kanban-target="card"]')
      countTarget.textContent = cards.length
    })
  }

  async persistMove(card, columnKey, previousContainer, nextSibling) {
    const url = card.dataset.taskUrl
    if (!url) return

    const task = this.customColumnsValue
      ? { board_column_id: columnKey === "unassigned" ? null : columnKey }
      : { status: columnKey }

    await this.saveMove(url, { task }, card, previousContainer, nextSibling)
  }

  async persistPlacement(card, columnKey, previousContainer, nextSibling) {
    this.savingOrder = true
    this.saveErrorTarget.classList.add("hidden")
    try {
      const payload = { task_id: card.dataset.taskId, column_key: columnKey, before_id: card.nextElementSibling?.dataset.taskId }
      if (!await this.saveMove(this.manualOrderUrlValue, payload, card, previousContainer, nextSibling)) {
        this.saveErrorTarget.classList.remove("hidden")
      }
    } finally {
      this.savingOrder = false
    }
  }

  async saveMove(url, payload, card, previousContainer, nextSibling) {
    try {
      const response = await fetch(url, {
        method: "PATCH",
        headers: {
          "Content-Type": "application/json",
          "Accept": "application/json",
          "X-CSRF-Token": this.csrfToken()
        },
        body: JSON.stringify(payload)
      })
      if (!response.ok) throw new Error("Task move failed")
      return true
    } catch {
      previousContainer.insertBefore(card, nextSibling?.parentElement === previousContainer ? nextSibling : null)
      this.updateCounts()
      return false
    }
  }

  csrfToken() {
    const meta = document.querySelector('meta[name="csrf-token"]')
    return meta ? meta.getAttribute("content") : ""
  }
}
