import { setOut } from "@/lib/going";
import { sentOnce } from "@/lib/sentOnce";

window.fetch = sentOnce(window.fetch.bind(window));

export const onRouterTransitionStart = setOut;
