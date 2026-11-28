// Info notices dismiss themselves: five seconds from data-flash-timeout,
// held while the pointer or focus is inside. Error notices carry no timeout
// and stay until closed.
//
// Dismissing runs the notice's own phx-click, the same commands as its close
// button (clear the flash on the server, hide it with the same transition),
// through liveSocket.execJS, never by clicking it: a synthetic click bubbles
// to the document, where it counts as a click outside every open dialog
// (phx-click-away) and Edit menu (app.js), and closes them. A controller page
// has no LiveView to run commands, and its flash was used up when the page
// rendered, so there the notice is only removed.
//
// Both page kinds need this. A controller page (login, setup, settings)
// renders its notice with the page, so the first scan finds it; a LiveView
// inserts one after a save, so a MutationObserver watches for new notices.

export function startFlashTimers() {
  const timers = new WeakMap()

  const watch = el => {
    if (timers.has(el)) return
    timers.set(el, timer(el))
  }

  const scan = node => {
    if (node.nodeType !== 1) return
    if (node.matches("[data-flash-timeout]")) watch(node)
    for (const el of node.querySelectorAll("[data-flash-timeout]")) watch(el)
  }

  for (const el of document.querySelectorAll("[data-flash-timeout]")) {
    watch(el)
  }

  new MutationObserver(records => {
    for (const record of records) {
      for (const node of record.addedNodes) {
        scan(node)
      }
      // A new message in a notice that is already up restarts its countdown.
      const flash = (record.target.nodeType === 1 ? record.target : record.target.parentElement)?.closest(
        "[data-flash-timeout]"
      )
      if (flash) timers.get(flash)?.restart()
    }
  }).observe(document.body, {childList: true, subtree: true, characterData: true})
}

function timer(el) {
  const timeout = Number(el.dataset.flashTimeout)
  let remaining = timeout
  let message = el.textContent
  let startedAt = null
  let handle = null
  let stopped = false
  const pausedBy = new Set()

  const start = () => {
    if (stopped || handle !== null || pausedBy.size > 0) return
    if (remaining <= 0) return dismiss()
    startedAt = Date.now()
    handle = setTimeout(dismiss, remaining)
  }

  const pause = reason => {
    pausedBy.add(reason)
    if (handle === null) return
    clearTimeout(handle)
    handle = null
    remaining -= Date.now() - startedAt
  }

  const resume = reason => {
    pausedBy.delete(reason)
    if (pausedBy.size === 0) start()
  }

  const stop = () => {
    stopped = true
    clearTimeout(handle)
    handle = null
    el.removeEventListener("click", stop)
    el.removeEventListener("pointerenter", pausePointer)
    el.removeEventListener("pointerleave", resumePointer)
    el.removeEventListener("focusin", pauseFocus)
    el.removeEventListener("focusout", resumeFocus)
  }

  const dismiss = () => {
    if (stopped) return
    stop()
    if (!el.isConnected) return
    if (el.closest("[data-phx-session]") && window.liveSocket) {
      window.liveSocket.execJS(el, el.getAttribute("phx-click"))
    } else {
      el.remove()
    }
  }

  const restart = () => {
    if (stopped) return
    const next = el.textContent
    if (next === message) return
    message = next
    remaining = timeout
    clearTimeout(handle)
    handle = null
    start()
  }

  const pausePointer = () => pause("pointer")
  const resumePointer = () => resume("pointer")
  const pauseFocus = () => pause("focus")
  const resumeFocus = e => {
    if (!el.contains(e.relatedTarget)) resume("focus")
  }

  el.addEventListener("click", stop)
  el.addEventListener("pointerenter", pausePointer)
  el.addEventListener("pointerleave", resumePointer)
  el.addEventListener("focusin", pauseFocus)
  el.addEventListener("focusout", resumeFocus)
  if (el.matches(":hover")) pausedBy.add("pointer")
  if (el.contains(document.activeElement)) pausedBy.add("focus")
  start()

  return {restart}
}
