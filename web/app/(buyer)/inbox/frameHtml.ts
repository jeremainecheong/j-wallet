// An email's HTML, ready for the reader's frame: links open in a new tab, and
// its dark styles follow the app's theme instead of the device's.
export function frameHtml(html: string, dark: boolean): string {
  return html
    .replace(/<head>/i, '<head><base target="_blank">')
    .replace(/\(prefers-color-scheme:\s*dark\)/g, dark ? "all" : "not all");
}
