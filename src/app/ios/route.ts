import { redirect } from "next/navigation";
import { APP_STORE } from "@/lib/site";

/** hyperanchor.app/ios: the app in the App Store, wherever its page there is. */
export function GET() {
  redirect(APP_STORE);
}
