import { useEffect } from 'react';
import { CheckCircle2, AlertTriangle, Info, XCircle } from 'lucide-react';
import { cn } from '@/lib/cn';

export type FlashTone = 'success' | 'error' | 'warning' | 'info';

export interface FlashMessage {
  tone: FlashTone;
  text: string;
}

const tones: Record<FlashTone, { box: string; icon: typeof Info }> = {
  success: { box: 'border-emerald-200 bg-emerald-50 text-emerald-900', icon: CheckCircle2 },
  error: { box: 'border-rose-200 bg-rose-50 text-rose-900', icon: XCircle },
  warning: { box: 'border-amber-200 bg-amber-50 text-amber-900', icon: AlertTriangle },
  info: { box: 'border-blue-200 bg-blue-50 text-blue-900', icon: Info },
};

/** Floating confirmation over the page; disappears on its own. */
export function Flash({
  message,
  onDone,
  duration = 4000,
}: {
  message: FlashMessage | null;
  onDone: () => void;
  duration?: number;
}) {
  useEffect(() => {
    if (!message) return;
    const timer = setTimeout(onDone, duration);
    return () => clearTimeout(timer);
  }, [message, onDone, duration]);

  if (!message) return null;

  const tone = tones[message.tone];
  const Icon = tone.icon;

  return (
    <div className="pointer-events-none fixed inset-x-0 top-4 z-[60] flex justify-center px-4 print:hidden">
      <div
        role="status"
        aria-live="polite"
        className={cn(
          'pointer-events-auto flex w-full max-w-lg items-start gap-3 rounded-xl border px-5 py-3 shadow-xl shadow-slate-900/10',
          tone.box,
        )}
      >
        <Icon className="mt-0.5 h-4 w-4 shrink-0" />
        <p className="flex-1 text-sm font-medium leading-relaxed">{message.text}</p>
        <button
          type="button"
          onClick={onDone}
          className="text-xs font-bold opacity-60 hover:opacity-100"
          aria-label="Dismiss"
        >
          ✕
        </button>
      </div>
    </div>
  );
}
