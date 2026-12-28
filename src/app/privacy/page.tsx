import type { Metadata } from "next";
import { LegalList, LegalPage, LegalSection, Strong } from "@/components/LegalPage";

export const metadata: Metadata = { title: "Privacy Policy — Hyperanchor" };

const CONTACT_EMAIL = "privacy@hyperanchor.app";

export default function PrivacyPage() {
  return (
    <LegalPage title="Privacy Policy" effective="December 28, 2026">
      <LegalSection n={1} title="Overview">
        <p>
          Hyperanchor (“we”, “us”) is a task planner. This policy explains what information we collect when you use Hyperanchor, how we use it
          and what choices you have.
        </p>
      </LegalSection>

      <LegalSection n={2} title="Information we collect">
        <LegalList>
          <li>
            <Strong>Account details.</Strong> When you sign in with Google, we receive your name, email address, profile picture and Google
            account ID. When you sign in with Apple, we receive your Apple account ID, your email address (or a private relay address if you
            choose to hide it) and, the first time only, your name. We keep these with your account, along with when you joined and last
            signed in. We never receive your password.
          </li>
          <li>
            <Strong>Your tasks.</Strong> Task titles, notes, dates, order, size and completion status that you create in Hyperanchor.
          </li>
          <li>
            <Strong>Your consent to the AI features.</Strong> Size guesses, Speak, “Plan with AI”, the AI summary, the obstacles on the Roadmap
            and the Agent send your words to the AI providers named in section 5. Before anything is sent to them, Hyperanchor asks you, on the web and in the app, saying what goes
            where and why. Until you allow it, and whenever you turn the AI features off in Settings, nothing is sent to them and the rest of
            Hyperanchor works as before. Your answer is kept on your device (in your browser, or in the app), for your account.
          </li>
          <li>
            <Strong>Your goals.</Strong> The goals you write in Hyperanchor: their names, notes and deadlines, and which of your tasks are
            steps towards them. If you have allowed the AI features and turn on “Plan with AI” for a goal, once a week its name, note and
            deadline and the titles of a few of its steps (done lately, planned, or suggested before) are sent to our AI provider, which
            suggests a few next steps. We keep those suggestions with the goal: older ones are cleared as new weeks are planned, and all of
            them when you delete the goal. One becomes a task only when you add it. With “Plan with AI” off, a goal is not sent for these
            weekly steps; the obstacles on the Roadmap and the Agent use your goals as described below.
          </li>
          <li>
            <Strong>Your calendars, in the iPhone and iPad app.</Strong> If you turn on Calendar in the app’s Settings and allow access, the app
            reads the events of the days you look at and shows them above your tasks. That happens on your device only: nothing from your
            calendars is sent to us or to anyone else, and we keep no copy of it. You can turn it off there, or in iOS Settings, at any time.
          </li>
          <li>
            <Strong>What you say or type on the Speak screen.</Strong> While you speak, your browser or the iPhone and iPad app records your
            voice and, at every pause, sends the phrase you have just said to our server (version 1.0 of the app sends the whole recording when
            you are done). The server passes it on to our speech-to-text provider, which turns it into text; the titles of your latest tasks and
            what you said just before go along with it, so the names and words you use are written down right. In Chrome and Edge on a computer,
            if you allow it, your browser also turns your speech into text as you speak, to show you the words as you say them and to have
            your tasks ready sooner; that involves the browser maker’s own speech service (for example Google’s in Chrome or Microsoft’s in
            Edge), and you can turn it off in Settings. The iPhone and iPad app does the same if you allow speech recognition, but only on your
            device, in the languages it can write down by itself: your speech is not sent to Apple for it. Where our speech-to-text isn’t set
            up, your browser or the app turns your speech into text itself (for example with Google’s service in Chrome or Apple’s in Safari and
            in the app). The text, or anything you type on that screen, is then sent to our AI provider to be sorted into tasks, together with
            the tasks already made from what you said before, so that “no, on Thursday” changes the right one. We do not keep the recording or
            the text: only the tasks found in it are saved, in your list, where you can undo, change or delete them. The screen also reads how
            loud the microphone is, to move the stars to your voice and to hear the pauses; that is worked out in your browser or in the app,
            and all that is sent of it, with the recording, is for how long a voice was heard.
          </li>
          <li>
            <Strong>Size guesses.</Strong> Once you allow the AI features, and unless you turn size guesses off in Settings, the title of a
            task you are writing, and the titles of your tasks that have no size yet, are sent to our AI provider, which guesses how big
            each task is; a few of your tasks that you sized yourself go along as examples. We keep only the size it guesses, with the task,
            marked as a guess; a size you pick yourself is never replaced.
          </li>
          <li>
            <Strong>The AI summary in Analytics.</Strong> When you ask for a summary, the numbers on that page and the titles of the tasks
            in that period are sent to our AI provider, which writes a few lines about it. We keep the summary it writes (which can quote
            your task titles), the period it is about and the number of tasks done when it was written, so you can read it again on any
            device and in its history. You can delete any summary there: its text is erased at once; the count of tasks stays, so the next
            summary for that period still waits its turn. Deleting your account deletes them all.
          </li>
          <li>
            <Strong>Obstacles on the Roadmap.</Strong> Once you allow the AI features, and unless you turn this off in Settings, each goal
            still open is sent to our AI provider when it is new, when its name, note or deadline change, when several steps have been
            added to it, when all that was named is behind you, and about once a month: its name, note and deadline, the day you set it,
            how many steps were done for it each week and the titles and days of the last few, the steps planned next with their days and
            sizes, the ones left undone, the obstacles named before and the ones you took off your Roadmap, the names and deadlines of
            your other goals, and how many tasks your weeks hold. It names the few places on the way where the goal is likely to get
            hard, with why and one thing to do about it ahead of time. We keep these with the goal until new ones replace them or you delete
            the goal; one you take off your Roadmap stays with the goal only so it isn’t named again. What your plan shows by itself, such
            as more steps than time, is worked out by the app, without AI.
          </li>
          <li>
            <Strong>The Agent.</Strong> Once you allow the AI features, when you ask the Agent to plan, your request is sent to our AI
            provider with what it needs to plan the way you do: the titles, dates and sizes of your tasks (those of your last days, the
            open and planned ones, what you do again and again, and older ones about the same things), your open goals with their notes
            and deadlines, and what you told the Agent to remember. The tasks it writes are kept like any other task of yours. We keep
            what it remembers with your account, until you change it or delete your account. Your requests are not kept on our servers;
            the day’s plans are kept in your browser, so that you can undo them. What an earlier version of the Agent made for your tasks
            stays with them until you delete the task or your account.
          </li>
          <li>
            <Strong>AI usage.</Strong> We keep a count of how often you use the AI features each day and of what they cost (in tokens), to
            apply a daily limit and to show you what is left. Never what was said or written.
          </li>
          <li>
            <Strong>Connected apps.</Strong> If you connect an app such as Claude to Hyperanchor, we keep which app it is (the name it gives
            itself), when you connected it and when it was last used, and its access codes, stored so that they can’t be read back.
          </li>
          <li>
            <Strong>Technical data.</Strong> Basic server logs such as IP address, browser or app version and request times, used to run and
            secure the service.
          </li>
        </LegalList>
      </LegalSection>

      <LegalSection n={3} title="How we use it">
        <LegalList>
          <li>To sign you in and keep your account secure.</li>
          <li>To store your tasks and goals and show them on any device you use.</li>
          <li>
            Once you allow the AI features: to turn what you say or type on the Speak screen into tasks, to guess how big your tasks are
            (unless you turn that off), to suggest steps for the goals you asked the AI to plan, to write the summary in Analytics when you
            ask for it, to mark where your goals may get hard on the Roadmap (unless you turn that off), and to let the Agent write
            your tasks for the days you ask it to plan.
          </li>
          <li>To fix problems and keep the service running.</li>
          <li>To tell you about important changes to Hyperanchor or this policy.</li>
        </LegalList>
        <p>We do not sell your data and do not use it for advertising.</p>
      </LegalSection>

      <LegalSection n={4} title="Google user data">
        <p>
          We request only basic profile access from Google (openid, email, profile). Hyperanchor’s use of information received from Google APIs
          adheres to the <a href="https://developers.google.com/terms/api-services-user-data-policy">Google API Services User Data Policy</a>,
          including the Limited Use requirements.
        </p>
      </LegalSection>

      <LegalSection n={5} title="Sharing">
        <p>
          We share data only with service providers that help us run Hyperanchor, such as hosting, database and authentication providers;
          OpenAI, whose speech-to-text model turns your recordings on the Speak screen into text; and Anthropic, whose Claude models sort
          that text into tasks, guess how big your tasks are, suggest steps for your goals, write the summary in Analytics, look ahead for obstacles on your Roadmap and run the Agent. They may use it only to provide those services to us. We may also disclose
          information if required by law.
        </p>
        <p>
          When you connect an app such as Claude to Hyperanchor, that app can read, add, change and delete your tasks and goals for as long as
          you keep it connected, at your request. What it does with them is governed by its own terms and privacy policy (for Claude,
          Anthropic’s). Nothing is shared with an app you haven’t connected yourself.
        </p>
      </LegalSection>

      <LegalSection n={6} title="Storage and security">
        <p>
          Your data is stored with our hosting and database providers and is encrypted in transit over HTTPS. We keep it for as long as your
          account is active. The iPhone app keeps a copy of your tasks on your device so it works offline; it is removed when you sign out. No
          method of storage is completely secure, but we take reasonable measures to protect your information.
        </p>
      </LegalSection>

      <LegalSection n={7} title="Cookies">
        <p>We use only essential cookies that keep you signed in. We do not use analytics or advertising cookies.</p>
      </LegalSection>

      <LegalSection n={8} title="Your choices">
        <p>
          You can export all of your tasks as a CSV file in Settings on the web. You can erase all of your tasks, goals and summaries in
          Settings and keep your account. You can delete your account at any time in Settings, on the web or
          in the iPhone app: your tasks, goals, summaries and profile are deleted and every connected app is disconnected, right away (copies in our providers’ backups expire within 30 days),
          you are signed out on every device and, if you use Sign in with Apple, Hyperanchor’s access to your Apple account is revoked. You can disconnect a connected app at any time in Settings → Connected apps: it loses access at once. You can also ask us to access, export, correct or delete
          your data by contacting us, and revoke Hyperanchor’s access in your{" "}
          <a href="https://myaccount.google.com/permissions">Google account settings</a> or in your Apple account’s Sign in with Apple settings.
        </p>
      </LegalSection>

      <LegalSection n={9} title="Children">
        <p>Hyperanchor is not intended for children under 13, and we do not knowingly collect their data.</p>
      </LegalSection>

      <LegalSection n={10} title="Changes">
        <p>
          If we change this policy, we will update the effective date above. For significant changes, we will notify you by email or in the app.
        </p>
      </LegalSection>

      <LegalSection n={11} title="Contact">
        <p>
          Questions about this policy: <a href={`mailto:${CONTACT_EMAIL}`}>{CONTACT_EMAIL}</a>
        </p>
      </LegalSection>
    </LegalPage>
  );
}
