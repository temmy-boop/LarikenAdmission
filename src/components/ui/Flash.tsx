import { useEffect } from 'react';
import { CheckCircle2, AlertTriangle, Info, XCircle } from 'lucide-react';
import { cn } from '@/lib/cn';

export type FlashTone = 'success' | 'error' | 'warning' | 'info';

export interface FlashMessage {
  tone: FlashTone;
  text: string;
  title?: string;
}

const tones: Record<
  FlashTone,
  { box: string; iconBox: string; bar: string; icon: typeof Info; title: string }
> = {
  success: {
    box: 'border-emerald-300 bg-emerald-50 text-emerald-800',
    iconBox: 'bg-emerald-600 text-white',
    bar: 'bg-emerald-500',
    icon: CheckCircle2,
    title: 'Success',
  },
  error: {
    box: 'border-rose-300 bg-rose-50 text-rose-800',
    iconBox: 'bg-rose-600 text-white',
    bar: 'bg-rose-500',
    icon: XCircle,
    title: 'Something went wrong',
  },
  warning: {
    box: 'border-amber-300 bg-amber-50 text-amber-800',
    iconBox: 'bg-amber-500 text-white',
    bar: 'bg-amber-500',
    icon: AlertTriangle,
    title: 'Heads up',
  },
  info: {
    box: 'border-blue-300 bg-blue-50 text-blue-800',
    iconBox: 'bg-blue-600 text-white',
    bar: 'bg-blue-500',
    icon: Info,
    title: 'Notice',
  },
};

/** Floating confirmation over the page; disappears on its own. */
export function Flash({
  message,
  onDone,
  duration = 4600,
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
        key={`${message.tone}-${message.text}`}
        role="status"
        aria-live="polite"
        className={cn(
          'animate-flash-in pointer-events-auto relative w-full max-w-md overflow-hidden rounded-2xl border-2 px-4 py-4 shadow-2xl shadow-slate-900/20 sm:px-5',
          tone.box,
        )}
      >
        <div className="flex items-start gap-3">
          <span
            className={cn(
              'flex h-10 w-10 shrink-0 items-center justify-center rounded-full shadow-sm',
              tone.iconBox,
            )}
          >
            <Icon className="h-5 w-5" />
          </span>
          <div className="min-w-0 flex-1 pt-0.5">
            <p className="text-[11px] font-black uppercase tracking-[0.14em] opacity-70">
              {message.title ?? tone.title}
            </p>
            <p className="mt-1 text-sm font-bold leading-snug sm:text-base">{message.text}</p>
          </div>
          <button
            type="button"
            onClick={onDone}
            className="rounded-md p-1 text-base font-bold leading-none opacity-50 transition hover:bg-black/5 hover:opacity-100"
            aria-label="Dismiss"
          >
            ✕
          </button>
        </div>
        <span className="absolute inset-x-0 bottom-0 h-1 bg-black/5">
          <span
            className={cn('animate-flash-bar block h-full', tone.bar)}
            style={{ animationDuration: `${duration}ms` }}
          />
        </span>
      </div>
    </div>
  );
}
