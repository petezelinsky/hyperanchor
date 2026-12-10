import type { Metadata } from "next";
import Link from "next/link";
import { LegalPage, LegalSection } from "@/components/LegalPage";

export const metadata: Metadata = { title: "Support — Hyperanchor" };

const CONTACT_EMAIL = "support@hyperanchor.app";

export default function SupportPage() {
  return (
    <LegalPage
      title="Support"
      intro={
        <>
          Questions, problems or ideas? Write to <a href={`mailto:${CONTACT_EMAIL}`}>{CONTACT_EMAIL}</a>.
        </>
      }
    >
      <LegalSection n={1} title="Signing in">
        <p>
          Sign in with Google or Apple, on the website or in the iPhone and iPad app. The same account shows the same tasks everywhere. Google and
          Apple sign-ins are separate accounts, even when they use the same email address.
        </p>
      </LegalSection>

      <LegalSection n={2} title="Your tasks on every device">
        <p>
          Changes are saved as you make them and show up on your other devices. In the app, changes you make without a connection are kept and
          sent as soon as you’re back online.
        </p>
      </LegalSection>

      <LegalSection n={3} title="Connect Claude" id="claude">
        <p>
          Hyperanchor works with Claude. Ask Claude what’s on your plate today, to add tasks from a chat, to move what you didn’t finish to
          tomorrow, or how your goals are going.
        </p>
        <ol className="flex list-decimal flex-col gap-1.5 pl-5 marker:text-ink-3">
          <li>In Claude, on the web or in the app, open Customize → Connectors, choose Add, then Add custom connector. On a Team or Enterprise plan, an owner of the organization adds it in Organization settings → Connectors.</li>
          <li>
            Name it Hyperanchor and paste <strong className="font-semibold break-all">https://hyperanchor.app/mcp</strong> as its URL. The same
            address is in Hyperanchor’s Settings, under Connected apps, with a Copy button.
          </li>
          <li>Choose Connect, sign in to Hyperanchor with the account you use, and choose Allow.</li>
        </ol>
        <p>
          Claude can then see your tasks and goals, and add, change, complete and delete them. To disconnect it, open Settings → Connected apps
          in Hyperanchor and choose Disconnect, or remove the connector in Claude.
        </p>
      </LegalSection>

      <LegalSection n={4} title="Deleting your account">
        <p>
          Open Settings and choose Delete account, on the website or in the app. This deletes all of your tasks and can’t be undone. If you signed
          in with Apple, Hyperanchor’s access to your Apple ID is revoked as well.
        </p>
      </LegalSection>

      <LegalSection n={5} title="Privacy">
        <p>
          What we store and why is described in the <Link href="/privacy">Privacy Policy</Link>; the rules of use are in the{" "}
          <Link href="/terms">Terms of Service</Link>.
        </p>
      </LegalSection>

      <LegalSection n={6} title="Contact">
        <p>
          Email <a href={`mailto:${CONTACT_EMAIL}`}>{CONTACT_EMAIL}</a> — tell us what happened and, if it’s about the app, which device you use.
        </p>
      </LegalSection>
    </LegalPage>
  );
}
