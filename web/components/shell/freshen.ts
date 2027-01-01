"use server";

import { refresh } from "next/cache";

/** Draws the page somebody has open again, with what is true now. */
export async function freshen() {
  refresh();
}
