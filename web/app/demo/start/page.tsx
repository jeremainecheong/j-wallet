import { redirect } from "next/navigation";
import { startOf } from "@/lib/demo/path";

export default function StartPage() {
  redirect(startOf("pay"));
}
