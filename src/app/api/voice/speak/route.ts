import { after, NextResponse, type NextRequest } from "next/server";
import { badRequest, currentUserId, errorCode, unauthorized } from "@/lib/api";
import { leftAfter, reserveSpeech, settleSpeech, today, type SpeechSpend } from "@/lib/budget";
import { AiError } from "@/lib/claude";
import { joinWords, madeUp, sameWords, type SpeakChange, type SpeakEvent } from "@/lib/speak";
import { readAsk, repeatEstimate, sortingConfigured, sortTalk, tokensOf } from "@/lib/speakWork";
import { AUDIO_MAX_BYTES, AUDIO_TYPES, hearingEstimate, transcribe, transcribeConfigured, TranscribeError } from "@/lib/transcribe";

// A phrase takes two seconds or so; the function may wait out a retry.
export const maxDuration = 60;
/** By then (ms) it gives up by itself, so that the tokens set aside for the phrase are given back. */
const GIVE_UP = 50_000;

const failure = (code: string, status: number) => NextResponse.json({ error: code }, { status });

/** The tokens left today. The app asks when Speak opens: it also wakes this function up, so the first phrase needn't. */
export async function GET() {
  const userId = await currentUserId();
  if (!userId) return unauthorized();
  return NextResponse.json({ left: (await today(userId)).left });
}

/** The recording, when there is one, as the speech service takes it; or what is wrong with it. */
function readAudio(audio: FormDataEntryValue | null) {
  if (audio === null) return null;
  if (typeof audio === "string" || !audio.size) return badRequest("Audio is required");
  const type = audio.type.split(";")[0].trim().toLowerCase();
  const ext = Object.hasOwn(AUDIO_TYPES, type) ? AUDIO_TYPES[type] : undefined;
  if (!ext) return badRequest("Unsupported audio");
  if (audio.size > AUDIO_MAX_BYTES) return failure("too_long", 413);
  return { blob: new Blob([audio], { type }), name: `speech.${ext}` };
}

/**
 * Speech → changes in the to-do list, a phrase at a time, while the person is still talking. The body is a form: `talk`
 * (JSON: `readAsk`, speakWork.ts: the date, what was said before, the tasks it has made so far) and `audio`, the
 * recording of the phrase (or none: `talk.words` holds the words). The answer is a line of JSON for every event, sent as
 * it happens (`SpeakEvent`, speak.ts): what was heard, each change in the list the moment Claude has written it, and the
 * end. Nothing is stored: the app keeps the tasks with POST /api/tasks. Errors before the answer begins carry a code:
 * `not_configured` (503), `limit` (429: not enough tokens left today), `too_long` (413); later ones are an `error` line:
 * `busy`, `failed`, `refused`, `not_configured`.
 */
export async function POST(req: NextRequest) {
  if (Number(req.headers.get("content-length") ?? 0) > AUDIO_MAX_BYTES + 100_000) return failure("too_long", 413);
  // The body arrives while the session is being checked.
  const [userId, form] = await Promise.all([currentUserId(), req.formData().catch(() => null)]);
  if (!userId) return unauthorized();
  const talk = form?.get("talk");
  let raw: unknown = null;
  try {
    raw = typeof talk === "string" ? JSON.parse(talk) : null;
  } catch {}
  const ask = readAsk(raw);
  if (typeof ask === "string") return badRequest(ask);
  const audio = readAudio(form?.get("audio") ?? null);
  if (audio instanceof NextResponse) return audio;
  if (!audio && !((ask.words || ask.open) && ask.sort)) return badRequest("Nothing to work on");
  if ((audio && !transcribeConfigured()) || (ask.sort && !sortingConfigured())) return failure("not_configured", 503);

  // The length the app reports, but never less than the recording's size implies (as in /api/voice/transcribe).
  const seconds = audio ? Math.max(1, ask.seconds, audio.blob.size / 6000) : 0;
  // Set aside before the calls, so the day's allowance holds even when phrases arrive side by side: hearing it, its words
  // (some twenty characters a second) and the tasks written for them, and what goes with every phrase.
  const words = ask.open.length + ask.words.length + (audio ? ask.guess.length || seconds * 20 : 0);
  const own = (audio ? hearingEstimate(seconds) : 0) + (ask.sort ? 2 * tokensOf(words) + 100 : 0);
  const again = ask.sort ? repeatEstimate(ask) : 0;
  const hold = await reserveSpeech(userId, ask.sort && !ask.earlier && !ask.list.length, own, again, ask.words.length);
  if (!hold) return failure("limit", 429);
  const spend: SpeechSpend = { input: 0, output: 0, again: 0 };

  const encoder = new TextEncoder();
  const gone = new AbortController();
  let out: ReadableStreamDefaultController<Uint8Array> | null = null;
  const put = (line: string) => {
    if (gone.signal.aborted || !out) return;
    try {
      out.enqueue(encoder.encode(line));
    } catch {
      gone.abort();
    }
  };
  const send = (event: SpeakEvent) => put(`${JSON.stringify(event)}\n`);
  const stream = new ReadableStream<Uint8Array>({
    start: (controller) => {
      out = controller;
      // Safari hands a page nothing of a streamed answer until its first kilobyte is there.
      put(`${" ".repeat(1024)}\n`);
    },
    // The page went away: nobody is left to add the tasks.
    cancel: () => gone.abort(),
  });

  const close = () => {
    try {
      if (!gone.signal.aborted) out?.close();
    } catch {
      // Already closed: the page went away.
    }
  };

  /** Sorts `text`: `heard` gets each change as it is written. What Claude reads besides the new words is repeated. */
  const sort = (text: string, heard: (change: SpeakChange) => void, signal: AbortSignal) =>
    sortTalk(
      { ...ask, words: text },
      heard,
      (cost) => {
        const fresh = Math.min(cost.input, tokensOf(text.length));
        spend.input += fresh;
        spend.output += cost.output;
        spend.again += cost.input - fresh;
      },
      signal,
    );

  const work = async () => {
    const late = setTimeout(() => {
      send({ type: "error", error: "busy" });
      close();
      gone.abort();
    }, GIVE_UP);
    // When the browser has already guessed the words, they are sorted while the recording is still being heard: if both
    // turn out the same, the tasks are ready that much sooner; if not, the guess is dropped and nobody sees it.
    const wrong = new AbortController();
    const held: SpeakChange[] = [];
    let right = false;
    let handed = false;
    const hand = (change: SpeakChange) => {
      if (!right) return void held.push(change);
      handed = true;
      send(change);
    };
    const early = audio && ask.sort && ask.guess ? sort(joinWords(ask.words, ask.guess), hand, AbortSignal.any([gone.signal, wrong.signal])) : null;
    early?.catch(() => {});
    try {
      let text = ask.words;
      if (audio) {
        const shown = joinWords(ask.context, ask.earlier.slice(-300));
        const said = await transcribe(
          audio.blob,
          audio.name,
          null,
          shown,
          seconds,
          (cost, read) => {
            spend.input += cost.input - read;
            spend.output += cost.output;
            spend.again += read;
          },
          { timeout: Math.ceil(10_000 + seconds * 1000), signal: gone.signal },
        );
        const heard = madeUp(said, ask.voice, seconds, shown) ? "" : said;
        send({ type: "text", text: heard });
        text = joinWords(ask.words, heard);
        right = !!early && sameWords(heard, ask.guess);
        if (right) held.forEach(hand);
        else wrong.abort();
      }
      // (nothing new was said: a thought left in the middle waits on, unless this is the end)
      let { open } = ask;
      if (ask.sort && (text || (open && ask.last))) {
        const guessed = right && early ? await early.catch((e) => (handed ? Promise.reject(e) : null)) : null;
        ({ open } = guessed ?? (await sort(text, send, gone.signal)));
      }
      send({ type: "done", left: leftAfter(hold, spend), open });
    } catch (e) {
      wrong.abort();
      const kind = e instanceof AiError || e instanceof TranscribeError ? e.kind : null;
      if (!kind) console.error("Speak failed:", errorCode(e));
      send({ type: "error", error: kind ?? "failed" });
    }
    // What a dropped guess cost is counted, too.
    await early?.catch(() => {});
    clearTimeout(late);
    await settleSpeech(hold, spend);
  };
  after(work().finally(close));

  return new Response(stream, {
    headers: { "Content-Type": "application/x-ndjson; charset=utf-8", "Cache-Control": "no-store, no-transform", "X-Accel-Buffering": "no" },
  });
}
