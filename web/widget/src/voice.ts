import type { Api, WidgetConfig } from "./api";

// Minimal typing for the Web Speech API (not in lib.dom for all browsers).
interface Recognition {
  lang: string;
  interimResults: boolean;
  onresult: ((e: { results: ArrayLike<ArrayLike<{ transcript: string }>> }) => void) | null;
  onend: (() => void) | null;
  onerror: (() => void) | null;
  start(): void;
  stop(): void;
}
type RecognitionCtor = new () => Recognition;

const ctor = (): RecognitionCtor | undefined => {
  const w = window as unknown as { SpeechRecognition?: RecognitionCtor; webkitSpeechRecognition?: RecognitionCtor };
  return w.SpeechRecognition ?? w.webkitSpeechRecognition;
};

export const voiceSupported = () => !!ctor();

/** Speech-to-text through the browser Web Speech API. */
export function listen(config: WidgetConfig | null, onText: (t: string) => void, onEnd: () => void): () => void {
  const R = ctor();
  if (!R) {
    onEnd();
    return () => {};
  }
  const r = new R();
  r.lang = config?.language === "ja" ? "ja-JP" : "en-US";
  r.interimResults = false;
  r.onresult = (e) => onText(e.results[0][0].transcript);
  r.onend = onEnd;
  r.onerror = onEnd;
  r.start();
  return () => r.stop();
}

/** Text-to-speech: browser speechSynthesis locally, Polly audio (via /tts) in the cloud. */
export async function speak(api: Api, config: WidgetConfig | null, text: string): Promise<void> {
  if (config?.tts_provider === "polly") {
    const url = await api.tts(text);
    if (url) {
      await new Audio(url).play();
      return;
    }
  }
  if ("speechSynthesis" in window) {
    const u = new SpeechSynthesisUtterance(text);
    u.lang = config?.language === "ja" ? "ja-JP" : "en-US";
    window.speechSynthesis.speak(u);
  }
}
