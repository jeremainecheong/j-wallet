import type { Metadata } from "next";

// How a page about jwallet looks when its address is shared in a chat: a frame of the film with its last words. Every other
// page, a shop's own above all, keeps the plain logo (app/opengraph-image.png).
export function shared(title: string, description: string): Pick<Metadata, "description" | "openGraph" | "twitter"> {
  const images = [{ url: "/film/share.jpg?v=people", width: 1200, height: 630, alt: "A regular collects a parcel in a small shop. Big chain loyalty, for every shop." }];
  return { description, openGraph: { title, description, siteName: "jwallet", type: "website", images }, twitter: { card: "summary_large_image", images } };
}
