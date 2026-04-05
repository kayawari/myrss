import { Controller } from "@hotwired/stimulus"

// Watches the sentinel element with IntersectionObserver.
// When visible, fetches the next page as a Turbo Stream response,
// which appends articles to #articles and replaces #scroll-sentinel.
// This keeps the DOM flat — no nested turbo-frames.
export default class extends Controller {
  static values = { url: String }

  connect() {
    this.observer = new IntersectionObserver(
      (entries) => {
        const entry = entries[0]
        if (entry && entry.isIntersecting) {
          this.loadMore()
        }
      },
      { rootMargin: "200px" }
    )

    this.observer.observe(this.element)
  }

  disconnect() {
    if (this.observer) {
      this.observer.disconnect()
    }
  }

  async loadMore() {
    // Stop observing to prevent duplicate requests
    this.observer.disconnect()

    const url = this.urlValue
    if (!url) return

    try {
      const response = await fetch(url, {
        headers: {
          "Accept": "text/vnd.turbo-stream.html",
          "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content
        }
      })

      if (response.ok) {
        const html = await response.text()
        Turbo.renderStreamMessage(html)
      }
    } catch (error) {
      // Silently fail — user can manually scroll again
      console.error("Infinite scroll fetch failed:", error)
    }
  }
}
