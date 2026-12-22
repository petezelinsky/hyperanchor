/** The version of the site, made with the build (next.config.ts): a page left open asks whether there is a newer one (src/lib/newVersion.ts). */
export const dynamic = "force-static";

export const GET = () => new Response(process.env.SITE_VERSION);
