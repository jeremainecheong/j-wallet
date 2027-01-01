/** Somebody asked their device for less motion. Only in the browser. */
export const calm = () => matchMedia("(prefers-reduced-motion: reduce)").matches;
