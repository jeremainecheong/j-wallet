import { sentOnce } from "@/lib/sentOnce";

window.fetch = sentOnce(window.fetch.bind(window));
