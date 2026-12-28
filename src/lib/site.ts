import { headers } from "next/headers";
import { isLang, langAsked, type Lang } from "./i18n";

/** The iPhone and iPad app in the App Store: its own page, in the store of whoever comes (the address names no country). */
export const APP_STORE = "https://apps.apple.com/app/id6849553321";
/** The way there that goes on a code to scan and in print: /ios sends whoever comes to the App Store (app/ios/route.ts). */
export const APP_LINK = "https://hyperanchor.app/ios";

/** The language a page is drawn in: the one picked on it (?lang=pl), else the first the browser asks for. */
export async function langOf(picked: string | string[] | undefined): Promise<Lang> {
  return isLang(picked) ? picked : langAsked((await headers()).get("accept-language"));
}
