"use client";

// The first stop for the keyboard on every page: past the header and the menu, straight to the page itself.
export function SkipLink() {
  return (
    <nav aria-label="Shortcuts">
      <a
        href="#content"
        onClick={(event) => {
          event.preventDefault();
          // Pages left behind stay in the document, hidden, so take the one on show.
          const main = [...document.querySelectorAll("main")].find((element) => element.checkVisibility());
          if (!main) return;
          main.tabIndex = -1;
          main.focus();
        }}
        className="bg-background text-foreground ring-ring sr-only z-[100] rounded-full px-5 py-3 text-sm font-medium shadow-lg focus:not-sr-only focus:fixed focus:top-3 focus:left-3 focus:px-5 focus:py-3 focus:ring-[3px] focus:outline-none"
      >
        Skip to the page
      </a>
    </nav>
  );
}
