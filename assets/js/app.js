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
import {hooks as colocatedHooks} from "phoenix-colocated/cooking_scheduler"
import topbar from "../vendor/topbar"

const csrfToken = document.querySelector("meta[name='csrf-token']").getAttribute("content")
const liveSocket = new LiveSocket("/live", Socket, {
  longPollFallbackMs: 2500,
  params: {_csrf_token: csrfToken},
  hooks: {...colocatedHooks},
})

// Show progress bar on live navigation and form submits
topbar.config({barColors: {0: "#e8935a"}, shadowColor: "rgba(0, 0, 0, .3)"})
window.addEventListener("phx:page-loading-start", _info => topbar.show(300))
window.addEventListener("phx:page-loading-stop", _info => topbar.hide())

// Glass surfaces: light follows the pointer (--mx/--my on the hovered .glass), and the
// aurora background drifts slightly with it (--px/--py on <html>, -1..1).
let rafId = null
window.addEventListener("pointermove", e => {
  if(rafId) return
  rafId = requestAnimationFrame(() => {
    rafId = null
    const root = document.documentElement
    root.style.setProperty("--px", (e.clientX / window.innerWidth - 0.5) * 2)
    root.style.setProperty("--py", (e.clientY / window.innerHeight - 0.5) * 2)
    const glass = e.target.closest && e.target.closest(".glass")
    if(glass){
      const r = glass.getBoundingClientRect()
      glass.style.setProperty("--mx", `${e.clientX - r.left}px`)
      glass.style.setProperty("--my", `${e.clientY - r.top}px`)
    }
  })
}, {passive: true})

// Server-requested focus, e.g. back to the ingredient name box after adding one.
window.addEventListener("phx:focus", e => {
  const el = document.getElementById(e.detail.id)
  if(el) el.focus()
})

// Selecting text in a one-line box with the mouse. On a Mac, drifting slightly above or below the
// text flips the selection to the start or end of the line, even while still inside the box. So
// follow the drag ourselves, counting only sideways movement. Browsers that can't say which
// letter is at a point keep their own behaviour.
let textDrag = null
const textEdges = input => {
  const {left, right} = input.getBoundingClientRect()
  const {paddingLeft, paddingRight} = getComputedStyle(input)
  return [left + input.clientLeft + parseFloat(paddingLeft), right - input.clientLeft - parseFloat(paddingRight)]
}
const letterAt = (input, x) => {
  const {top, height} = input.getBoundingClientRect()
  const [left, right] = textEdges(input)
  const caret = document.caretPositionFromPoint(Math.max(left + 1, Math.min(x, right - 1)), top + height / 2)
  if(!caret || caret.offsetNode !== input) return null
  // Chrome answers 0 over the arrow of a box with suggestions, which is past the text's end.
  return caret.offset === 0 && x > (left + right) / 2 ? input.value.length : caret.offset
}
const updateTextDrag = () => {
  const {input, anchor, x} = textDrag
  const letter = letterAt(input, x)
  if(letter === null) return
  const [start, end] = [Math.min(anchor, letter), Math.max(anchor, letter)]
  if(input.selectionStart === start && input.selectionEnd === end) return
  input.setSelectionRange(start, end, letter < anchor ? "backward" : "forward")
}
const followTextDrag = () => {
  if(!textDrag) return
  const {input, x} = textDrag
  const [left, right] = textEdges(input)
  // Past either end, scroll along a long name.
  if(x > right) input.scrollLeft += Math.min(x - right, 12)
  if(x < left) input.scrollLeft -= Math.min(left - x, 12)
  updateTextDrag()
  requestAnimationFrame(followTextDrag)
}
window.addEventListener("mousedown", e => {
  textDrag = null
  const input = e.target
  // Double clicks select by word and shift extends; both are left to the browser.
  const plain = e.button === 0 && e.detail === 1 && !e.shiftKey && !e.ctrlKey && !e.defaultPrevented
  if(!plain || !document.caretPositionFromPoint || !input.matches?.("input[type=text]:enabled")) return

  // The suggestions arrow.
  if(input.list && e.clientX > textEdges(input)[1] - 24) return

  const anchor = letterAt(input, e.clientX)
  if(anchor === null) return
  // A press on text that's already selected is for dragging it elsewhere.
  const {selectionStart: start, selectionEnd: end} = input
  if(document.activeElement === input && start < end && anchor >= start && anchor <= end) return

  e.preventDefault()
  input.focus({preventScroll: true})
  input.setSelectionRange(anchor, anchor)
  textDrag = {input, anchor, x: e.clientX}
  requestAnimationFrame(followTextDrag)
})
window.addEventListener("mousemove", e => {
  if(!textDrag) return
  if(e.buttons & 1) textDrag.x = e.clientX
  else textDrag = null
}, {passive: true})
window.addEventListener("mouseup", e => {
  if(!textDrag) return
  textDrag.x = e.clientX
  updateTextDrag()
  textDrag = null
})

// connect if there are any LiveViews on the page
liveSocket.connect()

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

