// If you want to use Phoenix channels, run `mix help phx.gen.channel`
// to get started and then uncomment the line below.
// import "./user_socket.js"

// You can include dependencies in two ways.
//
// The simplest option is to put them in assets/vendor and
// import them using relative paths:
//
//     import "../vendor/some-package.js"
//
// Alternatively, you can `npm install some-package --prefix assets` and import
// them using a path starting with the package name:
//
//     import "some-package"
//
// If you have dependencies that try to import CSS, esbuild will generate a separate `app.css` file.
// To load it, simply add a second `<link>` to your `root.html.heex` file.

// Include phoenix_html to handle method=PUT/DELETE in forms and buttons.
import "phoenix_html"
// Establish Phoenix Socket and LiveView configuration.
import {Socket} from "phoenix"
import {LiveSocket} from "phoenix_live_view"
import {hooks as colocatedHooks} from "phoenix-colocated/oaks"
import {hooks as heartwoodHooks} from "phoenix-colocated/heartwood_ui"
import {startFlashTimers} from "./flash"
import topbar from "../vendor/topbar"

// Info notices dismiss themselves, on LiveView and controller pages alike.
startFlashTimers()

// The API key login is gone: drop what it left in this browser.
for (const key of ["oak:api_key", "oak:session_timestamp", "oak:session_timeout_hours", "oak:settings_notice"]) {
  localStorage.removeItem(key)
}

// A key in the palette's field (OaksWeb.Workbench.Palette), for the hooks
// that drive it, on the workbench's pages and over the site's: Down/Up
// move, Enter goes (a command is a link, clicked here so its tab opens from
// the key press), Shift+Enter peeks, Esc closes. `keys` is the table's
// palette part (OaksWeb.Workbench.Keys).
function paletteKey(hook, keys, e) {
  const name = e.shiftKey && e.key === "Enter" ? "Shift+Enter" : e.key
  const action = keys[name]
  if (!action) return
  e.preventDefault()
  if (action === "escape") return hook.pushEvent("wb:escape", {})
  if (action === "down" || action === "up") return hook.pushEventTo("#palette", action, {})
  const selected = document.querySelector("#palette [data-palette-item][aria-selected='true']")
  if (selected?.hasAttribute("data-external")) return selected.click()
  hook.pushEventTo("#palette", "choose", {peek: action === "peek"})
}

const Hooks = {
  ...colocatedHooks,
  // heartwood_ui's components (the photo viewer), shared with gallformers.
  ...heartwoodHooks,
  // Photo list (DesignComponents.photo_list): drag a row by its handle,
  // or press Up or Down on the handle, to move it; the new order (each
  // row's data-photo-id) goes to the component the list is in when it
  // changed. Ported from gallformers' sortable_images.js, as a list.
  SortablePhotos: {
    mounted() {
      this.el.addEventListener("dragstart", e => this.start(e))
      this.el.addEventListener("dragover", e => this.over(e))
      this.el.addEventListener("drop", e => e.preventDefault())
      this.el.addEventListener("dragend", () => this.end())
      this.el.addEventListener("keydown", e => this.key(e))
    },
    rows() { return [...this.el.querySelectorAll(":scope > [data-photo-id]")] },
    order() { return this.rows().map(row => row.dataset.photoId) },
    start(e) {
      const row = e.target.closest("[data-grip]")?.closest("[data-photo-id]")
      if (!row) return
      this.dragging = row
      this.before = this.order().join()
      row.dataset.dragging = ""
      e.dataTransfer.effectAllowed = "move"
      e.dataTransfer.setData("text/plain", row.dataset.photoId)
      e.dataTransfer.setDragImage(row, 24, 24)
    },
    over(e) {
      if (!this.dragging) return
      e.preventDefault()
      e.dataTransfer.dropEffect = "move"
      const row = e.target.closest("[data-photo-id]")
      if (!row || row === this.dragging || row.parentElement !== this.el) return
      const box = row.getBoundingClientRect()
      this.el.insertBefore(this.dragging, e.clientY < box.top + box.height / 2 ? row : row.nextSibling)
    },
    end() {
      if (!this.dragging) return
      delete this.dragging.dataset.dragging
      this.dragging = null
      this.push()
    },
    key(e) {
      const grip = e.target.closest("[data-grip]")
      if (!grip || (e.key !== "ArrowUp" && e.key !== "ArrowDown")) return
      e.preventDefault()
      const row = grip.closest("[data-photo-id]")
      this.before = this.order().join()
      if (e.key === "ArrowUp" && row.previousElementSibling) this.el.insertBefore(row, row.previousElementSibling)
      if (e.key === "ArrowDown" && row.nextElementSibling) this.el.insertBefore(row.nextElementSibling, row)
      grip.focus()
      this.push()
    },
    push() {
      if (this.order().join() !== this.before) this.pushEventTo(this.el, this.el.dataset.event, {order: this.order()})
    }
  },
  // Taxonomy band (DesignComponents.taxonomy_band): the path is one line.
  // When it is too long for the band, mark it (data-overflow) and keep the
  // current taxon, at its end, in view; while anything is scrolled off to
  // the left, mark that too (data-scrolled, which fades the left edge).
  // Measured again when the band or the path's last step changes size, as
  // when the band's fonts arrive.
  PinCurrentTaxon: {
    mounted() {
      this.observer = new ResizeObserver(() => this.pin())
      this.observer.observe(this.el)
      this.el.addEventListener("scroll", () => this.mark(), {passive: true})
      this.pin()
    },
    updated() { this.pin() },
    destroyed() { this.observer?.disconnect() },
    pin() {
      const ol = this.el
      const last = ol.lastElementChild
      if (last !== this.last) {
        if (this.last) this.observer.unobserve(this.last)
        if (last) this.observer.observe(last)
        this.last = last
      }
      ol.toggleAttribute("data-overflow", ol.scrollWidth > ol.clientWidth)
      ol.scrollLeft = ol.scrollWidth
      this.mark()
    },
    mark() { this.el.toggleAttribute("data-scrolled", this.el.scrollLeft > 0) }
  },
  // Source tabs (DesignComponents.source_tabs): Left and Right (Home and
  // End) on a focused tab open the one beside it (the first, the last) and
  // keep the focus on it once the server has opened it.
  Tablist: {
    mounted() {
      this.el.addEventListener("keydown", e => {
        const tabs = [...this.el.querySelectorAll('[role="tab"]')]
        const i = tabs.indexOf(e.target)
        if (i < 0) return
        const next = {ArrowRight: i + 1, ArrowLeft: i - 1, Home: 0, End: tabs.length - 1}[e.key]
        if (next === undefined) return
        e.preventDefault()
        const tab = tabs[(next + tabs.length) % tabs.length]
        this.focusId = tab.id
        tab.focus()
        tab.click()
      })
    },
    updated() {
      if (this.focusId) document.getElementById(this.focusId)?.focus()
      this.focusId = null
    }
  },
  // A section's text in the workbench's writing view: an insert from the
  // trait list (section:insert, naming this section in data-section) goes
  // in at the caret, or over the selection, and the caret ends after it; a
  // field that hasn't had the focus yet has no caret, so it goes at the
  // end, on a line of its own. The field keeps the focus, the insert can
  // be undone, and the input event saves it as typing does (phx-change,
  // debounced), under the same lock.
  SectionText: {
    mounted() {
      this.focused = false
      this.el.addEventListener("focus", () => { this.focused = true })
      this.handleEvent("section:insert", ({section, text}) => {
        if (this.el.dataset.section !== String(section)) return
        const el = this.el
        let {selectionStart: start, selectionEnd: end} = el
        if (!this.focused) {
          start = end = el.value.length
          if (el.value !== "" && !el.value.endsWith("\n")) text = "\n" + text
        }
        el.focus()
        el.setSelectionRange(start, end)
        // execCommand keeps the insert in the field's undo history (and
        // sends the input event); where it isn't there, setRangeText.
        if (!document.execCommand("insertText", false, text)) {
          el.setRangeText(text, start, end, "end")
          el.dispatchEvent(new Event("input", {bubbles: true}))
        }
      })
    }
  },
  // The workbench's keys (OaksWeb.Workbench.Keys, whose table arrives in
  // data-keys and is the same one the ? list shows). On the page, outside a
  // text field and with no Cmd, Ctrl or Alt: S opens the palette, ? the key
  // list, Down/Up and j/k select the navigator's next or previous row,
  // Enter selects the focused row, f shows the next traits filter (on a
  // page with a navigator), Esc closes what is open or clears the
  // selection (the server decides).
  // In the palette's field: Down/Up move, Enter goes (a command is a link,
  // clicked here so its tab opens from the key press), Shift+Enter shows
  // the item in the context panel, Esc closes. In any other field, Esc
  // leaves it.
  // With the trait editor open (its root carries data-cite-target): c cites
  // the passage selected in a material's text (data-material-text), else
  // the focused claim or material (data-cite); u uses the focused source
  // claim (data-use); e goes to the editor's first field; # to the focused
  // value's tag field; @ opens the cite picker, where Enter cites the first
  // result. A cite button (data-cite-button) and an extract button
  // (data-extract-button) send their event from here, so they can read the
  // selection. A passage's start is the codepoint length of the text
  // before it, which the server locates exactly (Oaks.Citations.locate/3).
  // The same keys act in the writing view, whose section editor carries
  // data-cite-target too; w toggles the writing view on a species page. In
  // a section's text (data-at-cites), @ opens the cite picker instead of
  // typing, and @ typed into the picker's empty field closes it and types
  // a literal @ at the text's caret.
  // It also keeps the species recently opened in this browser
  // (localStorage, most recent first): a species page names its species in
  // data-opened, and the index (data-wants-recent) is sent the list. And
  // the writing view's pins, per species or taxon (data-pins names the
  // localStorage key, at most 50 refs such as claim:12): p or a pin button
  // (data-pin-button) pins or unpins the focused item (data-pin), and the
  // list is sent as wb:pins on mount and after each change; the server
  // resolves the refs against what it has loaded. On a taxon page, "add
  // the selection to the overview" (data-content-section-button) sends the
  // passage selected in the site text's textarea (data-content-text) with
  // the whole text, which the server saves first.
  WorkbenchKeys: {
    mounted() {
      this.keys = JSON.parse(this.el.dataset.keys)
      this.onKey = e => this.key(e)
      window.addEventListener("keydown", this.onKey)
      this.onClick = e => this.click(e)
      this.el.addEventListener("click", this.onClick)
      this.remember()
      if (this.el.hasAttribute("data-wants-recent")) this.pushEvent("wb:recent", {names: this.recent()})
      if (this.el.dataset.pins) this.pushEvent("wb:pins", {refs: this.pins()})
      // An observation the page opens for Jeff (one he pasted that is
      // already stored): shown, though it is in a folded group, and focused.
      // After the patch, which keeps the focus where it was (the field).
      this.handleEvent("wb:focus", ({id}) => setTimeout(() => {
        const el = document.getElementById(id)
        if (!el) return
        el.closest("details")?.setAttribute("open", "")
        el.focus({preventScroll: true})
        // A field of an observation brings the whole observation into view,
        // from its head; anything else, just itself.
        const observation = el.closest("[data-observation]")
        if (observation) observation.scrollIntoView({block: "start"})
        else el.scrollIntoView({block: "nearest"})
      }))
    },
    updated() { this.remember() },
    recent() {
      try { return JSON.parse(localStorage.getItem("workbench:recent")) || [] } catch (_e) { return [] }
    },
    remember() {
      const name = this.el.dataset.opened
      if (!name) return
      const names = [name, ...this.recent().filter(n => n !== name)].slice(0, 10)
      try { localStorage.setItem("workbench:recent", JSON.stringify(names)) } catch (_e) { /* storage off */ }
    },
    pins() {
      try { return JSON.parse(localStorage.getItem(this.el.dataset.pins)) || [] } catch (_e) { return [] }
    },
    // Pins or unpins a ref (the newest first, at most 50), and sends the list.
    pin(ref) {
      const key = this.el.dataset.pins
      if (!key || !ref) return false
      const pins = this.pins()
      const next = pins.includes(ref) ? pins.filter(p => p !== ref) : [ref, ...pins].slice(0, 50)
      try { localStorage.setItem(key, JSON.stringify(next)) } catch (_e) { /* storage off */ }
      this.pushEvent("wb:pins", {refs: next})
      return true
    },
    destroyed() {
      window.removeEventListener("keydown", this.onKey)
      this.el.removeEventListener("click", this.onClick)
    },
    key(e) {
      if (e.metaKey || e.ctrlKey || e.altKey || e.defaultPrevented || e.isComposing) return
      const target = e.target
      if (target.closest?.("[data-palette-input]")) return this.palette(e)
      if (target.closest?.("[data-cite-picker-input]")) {
        if (e.key === "Enter") { e.preventDefault(); document.querySelector("[data-cite-result]")?.click() }
        else if (e.key === "Escape") { e.preventDefault(); this.pushEvent("wb:escape", {}) }
        else if (e.key === "@" && target.value === "" && this.atText) {
          e.preventDefault()
          this.pushEvent("wb:escape", {})
          this.typeAt(this.atText, "@")
        }
        return
      }
      if (target.closest?.("[data-at-cites]") && e.key === "@") {
        if (this.target()) {
          e.preventDefault()
          this.atText = target.closest("[data-at-cites]")
          this.atCaret = [this.atText.selectionStart, this.atText.selectionEnd]
          this.pushEvent("wb:cite_picker", {})
        }
        return
      }
      if (target.closest?.("input, textarea, select, [contenteditable]")) {
        // Back to the observation being classified, so x and Esc act on it.
        // Esc in the add dialog closes it, as in the palette.
        if (e.key === "Escape" && target.closest("#observation-add")) this.pushEvent("wb:escape", {})
        else if (e.key === "Escape") { target.blur(); target.closest("[data-observation]")?.focus() }
        return
      }
      const action = this.keys.page[e.key]
      if (!action) return
      if (action === "palette") { e.preventDefault(); this.pushEvent("wb:palette", {}) }
      else if (action === "keys") { e.preventDefault(); this.pushEvent("wb:keys", {}) }
      else if (action === "escape") { this.pushEvent("wb:escape", {}) }
      else if (action === "filter") {
        // The rows change, so j/k start again from the selected row.
        if (document.getElementById("navigator")) {
          e.preventDefault()
          document.activeElement?.closest("[data-nav-row]")?.blur()
          this.pushEvent("wb:filter", {})
        }
      }
      else if (action === "next" || action === "prev") { this.move(e, action === "next" ? 1 : -1) }
      else if (action === "select") {
        const row = document.activeElement?.closest("[data-nav-row]")
        if (row) { e.preventDefault(); row.click() }
      }
      else if (action === "cite") { if (this.cite(document.activeElement?.closest("[data-cite]")?.dataset.cite)) e.preventDefault() }
      else if (action === "use") {
        const claim = document.activeElement?.closest("[data-use]")?.dataset.use
        if (claim && this.target()) { e.preventDefault(); this.pushEvent("w:use", {claim}) }
      }
      else if (action === "check" || action === "check_source") {
        const claim = document.activeElement?.closest("[data-check]")?.dataset.check
        if (claim) { e.preventDefault(); this.pushEvent(action === "check" ? "w:check" : "w:check_source", {claim}) }
      }
      else if (action === "edit") {
        // A focused observation opens to be classified; its first field
        // takes the focus as it appears.
        const observation = document.activeElement?.closest("[data-observation]")
        const first = observation
          ? observation.querySelector("[data-observation-first]") || observation.querySelector("[data-observation-open]")
          : document.querySelector("#trait-editor [data-editor-first], #section-editor [data-editor-first]")
        if (first) { e.preventDefault(); first.matches("button") ? first.click() : first.focus() }
      }
      else if (action === "tag") {
        const input = document.activeElement?.closest("[data-value], [data-observation]")?.querySelector("[data-tag-input]") ||
          document.querySelector("#section-editor [data-tag-input]")
        if (input) { e.preventDefault(); input.focus() }
      }
      else if (action === "cite_picker") {
        if (this.target()) { e.preventDefault(); this.atText = null; this.pushEvent("wb:cite_picker", {}) }
      }
      else if (action === "write") {
        if (document.getElementById("navigator") || document.getElementById("writing-view")) {
          e.preventDefault()
          this.pushEvent("wb:write", {})
        }
      }
      else if (action === "pin") {
        if (document.getElementById("pinboard") && this.pin(document.activeElement?.closest("[data-pin]")?.dataset.pin)) e.preventDefault()
      }
      else if (action === "choice") {
        const scope = document.activeElement?.closest("[data-observation]") || document.getElementById("observation-add")
        const button = scope?.querySelector(`[data-choice="${e.key}"]`)
        if (button) { e.preventDefault(); button.click() }
      }
      else if (action === "set_aside") {
        const button = document.activeElement?.closest("[data-material], [data-observation]")?.querySelector("[data-set-aside]")
        if (button) { e.preventDefault(); button.click() }
      }
    },
    // Types `text` at the caret the section's text had when the picker
    // opened, and lets LiveView see the change.
    typeAt(textarea, text) {
      const [start, end] = this.atCaret || [textarea.value.length, textarea.value.length]
      textarea.focus()
      textarea.setRangeText(text, start, end, "end")
      textarea.dispatchEvent(new Event("input", {bubbles: true}))
      this.atText = null
    },
    // The open editor's citation target (claim:<id> or character:<key>).
    target() { return document.querySelector("[data-cite-target]")?.dataset.citeTarget },
    // Cites into the open editor: the passage selected in a material's
    // text when there is one (within `scope`, when given), else `cited`.
    cite(cited, scope) {
      const target = this.target()
      if (!target) return false
      const passage = this.passage(scope)
      if (passage) this.pushEvent("w:cite", {target, ...passage})
      else if (cited) this.pushEvent("w:cite", {target, cited})
      else return false
      return true
    },
    passage(scope) {
      const sel = window.getSelection()
      if (!sel || sel.isCollapsed || !sel.rangeCount) return null
      const range = sel.getRangeAt(0)
      const text = range.startContainer.parentElement?.closest("[data-material-text]")
      if (!text || (scope && !scope.contains(text)) || !text.contains(range.endContainer)) return null
      const before = document.createRange()
      before.setStart(text, 0)
      before.setEnd(range.startContainer, range.startOffset)
      return {cited: "material:" + text.dataset.materialText, quote: range.toString(), hint: Array.from(before.toString()).length}
    },
    click(e) {
      const pin = e.target.closest?.("[data-pin-button]")
      if (pin) { e.preventDefault(); return this.pin(pin.dataset.pinRef) }
      const cite = e.target.closest?.("[data-cite-button]")
      if (cite) { e.preventDefault(); return this.cite(cite.dataset.cited, cite.closest("[data-material]")) }
      const fromContent = e.target.closest?.("[data-content-section-button]")
      if (fromContent) {
        e.preventDefault()
        const text = document.querySelector("[data-content-text]")
        if (!text) return
        const passage = text.value.substring(text.selectionStart, text.selectionEnd)
        return this.pushEvent("w:section_from_content", {passage, content: text.value})
      }
      const extract = e.target.closest?.("[data-extract-button]")
      if (extract) {
        e.preventDefault()
        const text = extract.closest("[data-description]")?.querySelector("[data-description-text]")
        const sel = window.getSelection()
        const character = document.querySelector("[data-cite-target]")?.dataset.character
        if (!text || !character || !sel || sel.isCollapsed || !text.contains(sel.anchorNode)) return
        this.pushEvent("w:extract", {source: extract.dataset.source, character, words: sel.toString()})
      }
    },
    // Select the next or previous navigator row, starting from the focused
    // row, else the selected one: focus it and follow its patch link.
    move(e, by) {
      const rows = [...document.querySelectorAll("[data-nav-row]")]
      if (!rows.length) return
      e.preventDefault()
      let i = rows.indexOf(document.activeElement?.closest("[data-nav-row]"))
      if (i < 0) i = rows.findIndex(row => row.hasAttribute("aria-current"))
      const next = rows[i < 0 ? (by > 0 ? 0 : rows.length - 1) : Math.min(Math.max(i + by, 0), rows.length - 1)]
      next.focus()
      next.scrollIntoView({block: "nearest"})
      if (next !== rows[i]) next.click()
    },
    palette(e) { paletteKey(this, this.keys.palette, e) }
  },
  // The workbench's palette over the site's pages, for a logged-in editor
  // (OaksWeb.Workbench.SitePalette, which renders this hook's element only
  // then): of the workbench's page keys only the palette's (S) acts,
  // outside a text field and with no Cmd, Ctrl or Alt; in the palette's
  // field, its own keys, as on the workbench.
  SitePaletteKeys: {
    mounted() {
      const keys = JSON.parse(this.el.dataset.keys)
      this.onKey = e => {
        if (e.metaKey || e.ctrlKey || e.altKey || e.defaultPrevented || e.isComposing) return
        if (e.target.closest?.("[data-palette-input]")) return paletteKey(this, keys.palette, e)
        if (e.target.closest?.("input, textarea, select, [contenteditable]")) return
        if (keys.page[e.key] !== "palette") return
        e.preventDefault()
        this.pushEvent("wb:palette", {})
      }
      window.addEventListener("keydown", this.onKey)
    },
    destroyed() { window.removeEventListener("keydown", this.onKey) }
  },
  TagInput: {
    mounted() {
      this.el.addEventListener("keydown", (e) => {
        if (e.key === "Enter" || e.key === ",") {
          e.preventDefault()
          const value = this.el.value.trim().replace(/,+$/, "")
          if (value) {
            // data-params (JSON) names what the tag is for, beside its value.
            const params = this.el.dataset.params ? JSON.parse(this.el.dataset.params) : {}
            this.pushEvent(this.el.dataset.addEvent, {...params, value: value})
            this.el.value = ""
          }
        }
      })
    }
  },
  // A workbench term or tag picker: the server filters its options as Jeff
  // types (the form's phx-change); arrows move the highlight, Enter (the
  // form's submit) or a click picks it, Esc or leaving the input closes it.
  // Focusing or clicking the input, or ↓ while it is closed, opens it on
  // what is typed: with nothing typed, a term picker lists all its terms.
  Picker: {
    mounted() {
      this.input = this.el.querySelector("[data-picker-input]")
      const push = (event, payload) => this.pushEvent(event, {picker: this.input.id, ...payload})
      // Through the form's phx-change, which carries what the server needs
      // to list the options (the picker's kind and target).
      const open = () => this.input.dispatchEvent(new Event("input", {bubbles: true}))
      const closed = () => this.input.getAttribute("aria-expanded") !== "true"
      this.input.addEventListener("keydown", (e) => {
        if (e.isComposing) return
        if (e.key === "ArrowDown" && closed()) {
          e.preventDefault()
          open()
        } else if (e.key === "ArrowDown" || e.key === "ArrowUp") {
          e.preventDefault()
          // With what is typed: the server drops a move made before it shows that.
          push("wb:pick_move", {by: e.key === "ArrowDown" ? 1 : -1, query: this.input.value})
        } else if (e.key === "Escape") {
          push("wb:pick_close", {})
        } else if (e.key === "," && "commaPicks" in this.input.dataset) {
          e.preventDefault()
          this.input.form.requestSubmit()
        }
      })
      this.input.addEventListener("blur", () => push("wb:pick_close", {blur: true}))
      this.input.addEventListener("focus", () => {
        push("wb:pick_focus", {})
        open()
      })
      this.input.addEventListener("click", () => closed() && open())
      // An option keeps the input focused, so picking it doesn't close it
      // first; its click (phx-click) sends the option itself.
      this.el.addEventListener("mousedown", (e) => {
        if (e.target.closest("[role=option]")) e.preventDefault()
      })
      // After a pick, the input empties: the page can't patch a focused input.
      this.handleEvent("picker:clear", ({id}) => {
        if (id === this.input.id) this.input.value = ""
      })
    },
    // Keeps the chosen option in view by scrolling the list alone: scrolling
    // the page too would pull it away from what was just brought into view.
    updated() {
      const option = this.el.querySelector("[role=option][aria-selected=true]")
      const list = option?.closest("[role=listbox]")
      if (!list) return
      const o = option.getBoundingClientRect(), l = list.getBoundingClientRect()
      if (o.top < l.top) list.scrollTop -= l.top - o.top
      else if (o.bottom > l.bottom) list.scrollTop += o.bottom - l.bottom
    }
  },
  SearchSync: {
    mounted() {
      this._headerInput = document.getElementById("header-search")
      this._headerForm = this._headerInput?.closest("form")
      if (!this._headerInput) return

      // Fill header with current query
      const query = this.el.dataset.query || ""
      this._headerInput.value = query

      // Debounced input handler → push LiveView event
      this._debounceTimer = null
      this._inputHandler = (e) => {
        clearTimeout(this._debounceTimer)
        this._debounceTimer = setTimeout(() => {
          this.pushEvent("search", {q: e.target.value})
        }, 300)
      }
      this._headerInput.addEventListener("input", this._inputHandler)

      // Prevent form submit; use LiveView navigation instead
      this._submitHandler = (e) => {
        e.preventDefault()
        clearTimeout(this._debounceTimer)
        this.pushEvent("search", {q: this._headerInput.value})
      }
      this._headerForm?.addEventListener("submit", this._submitHandler)
    },

    updated() {
      if (this._headerInput && this._headerInput !== document.activeElement) {
        this._headerInput.value = this.el.dataset.query || ""
      }
    },

    destroyed() {
      clearTimeout(this._debounceTimer)
      if (this._headerInput && this._inputHandler) {
        this._headerInput.removeEventListener("input", this._inputHandler)
      }
      if (this._headerForm && this._submitHandler) {
        this._headerForm.removeEventListener("submit", this._submitHandler)
      }
    }
  }
}

const csrfToken = document.querySelector("meta[name='csrf-token']").getAttribute("content")

// Connect params carried over from the static render: an element with
// data-connect-key and data-connect-value hands its value to the live
// mount (get_connect_params/1), so a choice the server made on the first
// render, such as the home page's oak at random, survives the connection.
const connectParams = () => {
  const params = {_csrf_token: csrfToken}
  document.querySelectorAll("[data-connect-key]").forEach(el => {
    params[el.dataset.connectKey] = el.dataset.connectValue
  })
  return params
}

const liveSocket = new LiveSocket("/live", Socket, {
  longPollFallbackMs: 2500,
  params: connectParams,
  hooks: Hooks,
})

// Show progress bar on live navigation and form submits
topbar.config({barColors: {0: "#29d"}, shadowColor: "rgba(0, 0, 0, .3)"})
window.addEventListener("phx:page-loading-start", _info => topbar.show(300))
window.addEventListener("phx:page-loading-stop", _info => topbar.hide())

// connect if there are any LiveViews on the page
liveSocket.connect()

// Click to copy: a [data-copy] element copies its value to the clipboard and
// says so in its [data-copy-status] child (the new agent token page). A
// document listener rather than a hook, since that page isn't a LiveView. If
// the clipboard is unavailable, the text is selected for a manual copy.
document.addEventListener("click", async e => {
  const el = e.target.closest("[data-copy]")
  if (!el) return
  const status = el.querySelector("[data-copy-status]")

  try {
    await navigator.clipboard.writeText(el.dataset.copy)
    el.dataset.copied = "true"
    if (status) status.textContent = "Copied"
  } catch (_err) {
    const range = document.createRange()
    range.selectNodeContents(el.querySelector(".settings-copy-text") || el)
    window.getSelection().removeAllRanges()
    window.getSelection().addRange(range)
    if (status) status.textContent = "Press Ctrl+C or Cmd+C to copy"
  }
})

// The masthead search (OaksWeb.Layouts.site_header): "/" focuses it from
// anywhere except a field the reader is typing in.
document.addEventListener("keydown", e => {
  if (e.key !== "/" || e.ctrlKey || e.metaKey || e.altKey || e.defaultPrevented) return
  if (e.target.closest?.("input, textarea, select, [contenteditable]")) return
  const search = document.getElementById("header-search")
  if (!search) return
  e.preventDefault()
  search.focus()
  search.select()
})

// Menus built on <details data-menu> (the masthead's Editor menu, a
// page's Edit menu) close on Escape, on a click outside them and when one
// of their items is chosen. Document listeners rather than phx-click-away,
// so the menu also closes on the controller pages.
document.addEventListener("click", e => {
  for (const menu of document.querySelectorAll("details[data-menu][open]")) {
    const chose = menu.contains(e.target) && e.target.closest("li a, li button")
    if (!menu.contains(e.target) || chose) menu.open = false
  }
})
document.addEventListener("keydown", e => {
  if (e.key !== "Escape") return
  for (const menu of document.querySelectorAll("details[data-menu][open]")) {
    const hadFocus = menu.contains(document.activeElement)
    menu.open = false
    if (hadFocus) menu.querySelector("summary")?.focus()
  }
})

// expose liveSocket on window for web console debug logs and latency simulation:
// >> liveSocket.enableDebug()
// >> liveSocket.enableLatencySim(1000)  // enabled for duration of browser session
// >> liveSocket.disableLatencySim()
window.liveSocket = liveSocket

// The lines below enable quality of life phoenix_live_reload
// development features:
//
//     1. stream server logs to the browser console
//     2. click on elements to jump to their definitions in your code editor
//
if (process.env.NODE_ENV === "development") {
  window.addEventListener("phx:live_reload:attached", ({detail: reloader}) => {
    // Enable server log streaming to client.
    // Disable with reloader.disableServerLogs()
    reloader.enableServerLogs()

    // Open configured PLUG_EDITOR at file:line of the clicked element's HEEx component
    //
    //   * click with "c" key pressed to open at caller location
    //   * click with "d" key pressed to open at function component definition location
    let keyDown
    window.addEventListener("keydown", e => keyDown = e.key)
    window.addEventListener("keyup", _e => keyDown = null)
    window.addEventListener("click", e => {
      if(keyDown === "c"){
        e.preventDefault()
        e.stopImmediatePropagation()
        reloader.openEditorAtCaller(e.target)
      } else if(keyDown === "d"){
        e.preventDefault()
        e.stopImmediatePropagation()
        reloader.openEditorAtDef(e.target)
      }
    }, true)

    window.liveReloader = reloader
  })
}

