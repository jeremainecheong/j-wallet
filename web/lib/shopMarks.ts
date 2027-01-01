import type { Mark } from "@/lib/shopLook";

// The shops' own drawings, each filling its tile in 100 by 100. A shape without a fill is in the colour of the tile's ink. line is
// how thick an outline of the same colour goes round it, and put moves it by x and y and scales it. Pages (ShopMark) and the PDF
// of an invoice draw the same ones.
export type Shape = { d: string; fill?: string; line?: number; ends?: "round"; corners?: "round"; put?: readonly [number, number, number] };

const book = (x: number, y: number, width: number, height: number, fill: string): Shape => ({
  d: `M${x + 4} ${y}h${width - 8}a4 4 0 0 1 4 4v${height - 8}a4 4 0 0 1 -4 4h${8 - width}a4 4 0 0 1 -4 -4v${8 - height}a4 4 0 0 1 4 -4Z`,
  fill,
});

export const MARKS: Record<Mark, readonly Shape[]> = {
  leaf: [
    {
      d: "M50 96C50 60 50 36 50 6M50 78C34 76 22 64 18 46C36 46 48 58 50 78ZM50 78C66 76 78 64 82 46C64 46 52 58 50 78ZM50 50C38 48 28 38 26 22C40 24 49 34 50 50ZM50 50C62 48 72 38 74 22C60 24 51 34 50 50Z",
      line: 5,
      ends: "round",
      put: [13, 12, 0.74],
    },
  ],
  pole: [-40, 0, 40, 80, 120].flatMap((x) => [
    { d: `M${x} 110L${x + 62} -10h18L${x + 18} 110Z`, fill: "#b5322c" },
    { d: `M${x + 20} 110L${x + 82} -10h14L${x + 34} 110Z`, fill: "#27405a" },
  ]),
  books: [book(12, 20, 17, 66, "#a8492b"), book(32, 32, 15, 54, "#27405a"), book(50, 14, 18, 72, "#d9a441"), book(71, 26, 16, 60, "#1b2a3a")],
  pine: [{ d: "M50 14L73 54H27Z", line: 6, corners: "round" }, { d: "M61 77a11 11 0 1 1 -22 0a11 11 0 1 1 22 0Z" }],
  vase: [{ d: "M39 16H61V28C61 38 78 46 78 62C78 78 66 86 50 86C34 86 22 78 22 62C22 46 39 38 39 28Z", line: 5, corners: "round" }],
};
