// jwallet for any website: <jwallet-button> and window.JWallet. Guide: /docs/website
// Served as it is written here: no build step, no dependencies, and safe under a strict Content-Security-Policy.
(() => {
  "use strict";
  if (window.JWallet) return;

  const script = document.currentScript || document.querySelector('script[src*="/embed/v1.js"]');
  const home = new URL(script.src).origin;
  const MARK = "M36 33C40.89 33 45.59 32.22 50 30.78L50 39.51C50 45.26 46.76 48.5 41.01 48.5L22.99 48.5C17.24 48.5 14 45.26 14 39.51L14 27.27C20.5 30.92 28.01 33 36 33ZM22.99 15.5L41.01 15.5C46.76 15.5 50 18.74 50 24.49L50 26.55C45.63 28.13 40.92 29 36 29C27.95 29 20.45 26.68 14.12 22.68C14.74 18.06 17.87 15.5 22.99 15.5Z";
  // How long the checkout may take to appear before we offer it in a tab of its own.
  const PATIENCE = 12000;

  const make = (tag, attributes = {}, ...children) => {
    const element = document.createElement(tag);
    for (const [name, value] of Object.entries(attributes)) element.setAttribute(name, value);
    element.append(...children);
    return element;
  };

  // A style sheet made by script, unlike a <style> tag, is allowed under a policy without 'unsafe-inline'.
  const styled = (root, css) => {
    try {
      const sheet = new CSSStyleSheet();
      sheet.replaceSync(css);
      root.adoptedStyleSheets = [sheet];
    } catch {
      root.append(make("style", {}, css));
    }
  };

  // An address on the web, or null. Keeps javascript: and the like out of a redirect.
  const webAddress = (value) => {
    try {
      const url = new URL(value, document.baseURI);
      return /^https?:$/.test(url.protocol) ? url : null;
    } catch {
      return null;
    }
  };

  const framed = () => {
    try {
      return window.self !== window.top;
    } catch {
      return true;
    }
  };

  const CHECKOUT_CSS = `
    :host { all: initial; }
    dialog { position: fixed; inset: 0; box-sizing: border-box; width: min(27.5rem, 100vw - 2rem); max-width: none; max-height: none;
      height: min(var(--content, 34rem), 100dvh - 3rem); margin: auto; padding: 0; border: 0; border-radius: 1.75rem; overflow: hidden;
      background: #fff; box-shadow: 0 40px 90px -30px rgb(0 0 0 / .55); outline: none; transition: height .25s ease; }
    dialog::backdrop { background: rgb(10 10 10 / .55); backdrop-filter: blur(3px); }
    dialog[open] { animation: rise .28s cubic-bezier(.2, .8, .2, 1); }
    dialog[open]::backdrop { animation: fade .2s ease; }
    iframe { display: block; width: 100%; height: 100%; border: 0; opacity: 0; transition: opacity .2s ease; }
    .ready iframe { opacity: 1; }
    button { position: absolute; z-index: 1; top: 1rem; right: 1rem; display: grid; place-items: center; width: 2.75rem; height: 2.75rem; padding: 0;
      border: 0; border-radius: 50%; background: none; cursor: pointer; }
    button i { display: grid; place-items: center; width: 2rem; height: 2rem; border-radius: 50%; background: rgb(60 60 60 / .75); color: #fff; }
    button:hover i { background: rgb(40 40 40 / .95); }
    button:focus-visible { outline: 3px solid #fff; outline-offset: -4px; box-shadow: inset 0 0 0 2px #0a0a0a; }
    .wait { position: absolute; inset: 0; display: grid; align-content: center; justify-items: center; gap: 1rem; padding: 2rem; text-align: center;
      font: 500 1rem/1.5 system-ui, sans-serif; color: #0a0a0a; }
    .ready .wait { display: none; }
    .wait::before { content: ""; width: 1.75rem; height: 1.75rem; border-radius: 50%; border: 2.5px solid rgb(120 120 120 / .3); border-top-color: currentColor;
      animation: turn .8s linear infinite; }
    .late .wait::before { display: none; }
    .wait p { margin: 0; }
    .wait a { color: inherit; }
    .wait a, .wait p { display: none; }
    .late .wait a, .late .wait p { display: block; }
    @media (max-width: 40rem) {
      dialog { width: 100vw; height: min(var(--content, 34rem), 100dvh - 1.5rem); margin: auto 0 0; border-radius: 1.75rem 1.75rem 0 0; }
    }
    @media (prefers-color-scheme: dark) { dialog { background: #171717; } .wait { color: #fafafa; } }
    @media (prefers-reduced-motion: reduce) { dialog, dialog[open], dialog[open]::backdrop, iframe { animation: none; transition: none; } }
    @keyframes rise { from { opacity: 0; transform: translateY(1.5rem); } }
    @keyframes fade { from { opacity: 0; } }
    @keyframes turn { to { transform: rotate(1turn); } }`;

  // One checkout in a window over the page. It is made once and can be shown again until it is paid.
  class Checkout {
    constructor({ link, order, onPaid, onClose }) {
      if (!link === !order) throw new TypeError("JWallet.open needs a link or an order");
      const what = link ? `pay/${encodeURIComponent(link)}` : `checkout/${encodeURIComponent(order)}`;
      this.link = link ?? null;
      this.address = `${home}/${what}`;
      this.onPaid = onPaid;
      this.onClose = onClose;
      this.busy = false;
      this.paid = null;
      this.host = make("div");
      this.frame = make("iframe", {
        src: `${home}/embed/${what}?parent=${encodeURIComponent(location.origin)}`,
        title: "Checkout",
        allow: "payment",
      });
      const close = make("button", { type: "button", "aria-label": "Close checkout" });
      const cross = document.createElementNS("http://www.w3.org/2000/svg", "svg");
      for (const [name, value] of Object.entries({ viewBox: "0 0 12 12", width: "12", "aria-hidden": "true" })) cross.setAttribute(name, value);
      const lines = document.createElementNS("http://www.w3.org/2000/svg", "path");
      for (const [name, value] of Object.entries({ d: "M2 2l8 8M10 2l-8 8", stroke: "currentColor", "stroke-width": "1.8", fill: "none" })) lines.setAttribute(name, value);
      cross.append(lines);
      close.append(make("i", {}, cross));
      const elsewhere = make("a", { href: this.address, target: "_blank", rel: "noopener" }, "Open the checkout in a new tab");
      this.dialog = make("dialog", { "aria-label": "Checkout" }, close, this.frame, make("div", { class: "wait", role: "status" }, make("p", {}, "This is taking longer than usual."), elsewhere));
      const root = this.host.attachShadow({ mode: "open" });
      styled(root, CHECKOUT_CSS);
      root.append(this.dialog);

      this.hear = this.hear.bind(this);
      close.addEventListener("click", () => this.close());
      this.dialog.addEventListener("cancel", (event) => {
        event.preventDefault();
        this.close();
      });
      this.dialog.addEventListener("click", (event) => event.target === this.dialog && this.close());
      window.addEventListener("message", this.hear);
      document.body.append(this.host);
    }

    show() {
      if (this.dialog.open) return;
      this.overflow = document.documentElement.style.overflow;
      document.documentElement.style.overflow = "hidden";
      this.dialog.showModal();
      this.late = setTimeout(() => this.dialog.classList.add("late"), PATIENCE);
    }

    // Only our own frame, from our own address, is listened to.
    hear(event) {
      if (event.origin !== home || event.source !== this.frame.contentWindow || event.data?.jwallet !== 1) return;
      const { type, height, busy, payment } = event.data;
      if (type === "ready") {
        clearTimeout(this.late);
        this.dialog.classList.remove("late");
        this.dialog.classList.add("ready");
      } else if (type === "size" && height > 0) {
        this.dialog.style.setProperty("--content", `${Math.ceil(height)}px`);
      } else if (type === "busy") {
        this.busy = Boolean(busy);
      } else if (type === "paid" && !this.paid) {
        this.busy = false;
        this.paid = { ...payment, link: this.link };
        this.onPaid?.(this.paid);
      } else if (type === "close") {
        this.close();
      }
    }

    // A payment on its way is not walked away from by a stray tap.
    close() {
      if (this.busy || !this.dialog.open) return;
      clearTimeout(this.late);
      this.dialog.close();
      document.documentElement.style.overflow = this.overflow;
      this.onClose?.(this.paid);
      if (this.paid) this.remove();
    }

    remove() {
      window.removeEventListener("message", this.hear);
      this.host.remove();
      this.gone = true;
    }
  }

  // Inside a page builder's own small frame a window over the page would be cut off, so the checkout gets a tab.
  const inTab = ({ link, order }) => window.open(`${home}/${link ? `pay/${encodeURIComponent(link)}` : `checkout/${encodeURIComponent(order)}`}`, "_blank", "noopener");

  const open = (options = {}) => {
    const { onClose } = options;
    if (framed()) {
      inTab(options);
      return { close() {} };
    }
    const checkout = new Checkout({
      ...options,
      onClose(payment) {
        if (!payment) checkout.remove();
        onClose?.(payment);
      },
    });
    checkout.show();
    return { close: () => checkout.close() };
  };

  const BUTTON_CSS = `
    :host { display: inline-block; max-width: 100%; font-family: inherit; --bg: #0a0a0a; --ink: #fff; --edge: transparent; }
    :host([hidden]) { display: none; }
    :host([look="light"]) { --bg: #fff; --ink: #0a0a0a; --edge: rgb(10 10 10 / .16); }
    :host([look="outline"]) { --bg: transparent; --ink: currentColor; --edge: currentColor; }
    :host([layout="card"]) { display: block; width: 100%; }
    button { box-sizing: border-box; display: inline-flex; align-items: center; justify-content: center; gap: .6em; max-width: 100%; min-height: 3em; padding: .6em 1.5em;
      border: 1px solid var(--jwallet-button-border, var(--edge)); border-radius: var(--jwallet-button-radius, 99rem); background: var(--jwallet-button-background, var(--bg));
      color: var(--jwallet-button-color, var(--ink)); font-family: inherit; font-size: 1rem; font-weight: 600; line-height: 1.25; text-align: center; cursor: pointer; transition: transform .1s ease, opacity .15s ease; }
    :host([shape="rounded"]) button { border-radius: var(--jwallet-button-radius, .75rem); }
    :host([shape="square"]) button { border-radius: var(--jwallet-button-radius, 0); }
    button:hover { opacity: .88; }
    button:active { transform: scale(.98); }
    button:focus-visible { outline: 3px solid Highlight; outline-offset: 2px; }
    button[disabled] { cursor: not-allowed; opacity: .55; }
    svg { flex: none; width: 1.15em; height: 1.15em; fill: currentColor; }
    [disabled] svg { display: none; }
    .card { box-sizing: border-box; display: grid; gap: .35rem; padding: 1.5rem; border: 1px solid color-mix(in srgb, currentColor 14%, transparent); border-radius: var(--jwallet-card-radius, 1.25rem); }
    .card button { width: 100%; margin-top: 1rem; }
    .title { font-size: 1.125rem; font-weight: 600; line-height: 1.35; }
    .text { font-size: .9375rem; line-height: 1.5; opacity: .75; }
    .price { margin-top: .4rem; font-size: 1.5rem; font-weight: 600; letter-spacing: -.02em; font-variant-numeric: tabular-nums; }
    @media (prefers-reduced-motion: reduce) { button { transition: none; } }`;

  const sales = new Map();
  const forSale = (link) => {
    if (!sales.has(link)) {
      const asked = fetch(`${home}/embed/api/links/${encodeURIComponent(link)}`, { credentials: "omit" }).then((answer) => (answer.ok ? answer.json() : null)).catch(() => null);
      sales.set(link, asked);
    }
    return sales.get(link);
  };

  const NOT_FOR_SALE = { sold_out: "Sold out", closed: "No longer on sale", paused: "Not available right now" };

  class Button extends HTMLElement {
    static observedAttributes = ["link", "layout"];

    connectedCallback() {
      this.draw();
    }

    disconnectedCallback() {
      if (this.checkout && !this.checkout.dialog.open) {
        this.checkout.remove();
        this.checkout = null;
      }
    }

    attributeChangedCallback(name, before, now) {
      if (!this.isConnected || before === now) return;
      if (name === "link") this.disconnectedCallback();
      this.draw();
    }

    // What the page wrote inside the tag is the button's text, and what people get where scripts are off.
    get label() {
      return this.textContent.trim() || "Buy now";
    }

    draw() {
      if (!this.shadowRoot) {
        styled(this.attachShadow({ mode: "open", delegatesFocus: true }), BUTTON_CSS);
        // The text can change, or arrive after the tag.
        new MutationObserver(() => this.label === this.shown || this.draw()).observe(this, { childList: true, characterData: true, subtree: true });
      }
      const link = this.getAttribute("link");
      this.shown = this.label;
      const words = make("span", {}, this.shown);
      const mark = document.createElementNS("http://www.w3.org/2000/svg", "svg");
      mark.setAttribute("viewBox", "14 14 36 36");
      mark.setAttribute("aria-hidden", "true");
      const path = document.createElementNS("http://www.w3.org/2000/svg", "path");
      path.setAttribute("d", MARK);
      mark.append(path);
      const button = make("button", { type: "button", part: "button", "aria-haspopup": "dialog" }, mark, words);
      button.addEventListener("click", () => this.open());
      for (const near of ["pointerenter", "touchstart", "focus"]) button.addEventListener(near, () => this.prepare(), { passive: true });
      const card = this.getAttribute("layout") === "card" ? make("div", { class: "card", part: "card" }, button) : null;
      this.shadowRoot.replaceChildren(card ?? button);
      if (!link) return;
      forSale(link).then((sale) => {
        if (!sale || this.getAttribute("link") !== link || !button.isConnected) return;
        if (card) {
          const text = sale.description ? [make("span", { class: "text", part: "description" }, sale.description)] : [];
          button.before(make("span", { class: "title", part: "title" }, sale.title), ...text, make("span", { class: "price", part: "price" }, sale.price));
        }
        const why = NOT_FOR_SALE[sale.availability];
        if (why) {
          words.textContent = why;
          button.disabled = true;
        }
      });
    }

    // Starts loading the checkout when a finger or a pointer comes near, so it is there on the click.
    prepare() {
      const link = this.getAttribute("link");
      if (!link || framed() || (this.checkout && !this.checkout.gone)) return;
      this.checkout = new Checkout({
        link,
        onPaid: (payment) => this.tell("jwallet:paid", payment),
        onClose: (payment) => {
          this.tell("jwallet:close", payment);
          const next = payment && this.getAttribute("success-url");
          const url = next && webAddress(next);
          if (!url) return;
          url.searchParams.set("order_id", payment.order);
          location.assign(url);
        },
      });
    }

    open() {
      const link = this.getAttribute("link");
      if (!link) return;
      if (framed()) return void inTab({ link });
      this.prepare();
      this.checkout.show();
    }

    tell(name, detail) {
      this.dispatchEvent(new CustomEvent(name, { detail, bubbles: true, composed: true }));
    }
  }

  window.JWallet = Object.freeze({ open });
  customElements.define("jwallet-button", Button);
  document.dispatchEvent(new CustomEvent("jwallet:ready"));
})();
