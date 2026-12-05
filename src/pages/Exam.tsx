import { useEffect, useMemo, useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { Clock, PlayCircle, Send } from 'lucide-react';
import { supabase } from '@/lib/supabase';
import { Alert, Badge, Button, Card, Spinner } from '@/components/ui';

interface Attempt {
  id: string;
  status: string;
  score: number | null;
  total: number | null;
}

interface AvailableExam {
  id: string;
  title: string;
  subject: string | null;
  class_level: string | null;
  job_title?: string | null;
  duration: number;
  questions: number;
  attempt: Attempt | null;
}

interface ActiveExam {
  attempt_id: string;
  status: string;
  started_at: string;
  duration: number;
  title: string;
  subject: string | null;
  class_level: string | null;
  total_marks: number;
  answers: Record<string, string> | null;
  questions: { id: string; text: string; options: string[] }[];
}

function clock(seconds: number): string {
  const m = Math.floor(Math.max(0, seconds) / 60);
  const s = Math.max(0, seconds) % 60;
  return `${String(m).padStart(2, '0')}:${String(s).padStart(2, '0')}`;
}

export default function Exam() {
  const queryClient = useQueryClient();
  const [active, setActive] = useState<ActiveExam | null>(null);
  const [answers, setAnswers] = useState<Record<string, string>>({});
  const [result, setResult] = useState<{ score: number; total: number } | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [secondsLeft, setSecondsLeft] = useState(0);
  const [index, setIndex] = useState(0);

  const exams = useQuery({
    queryKey: ['my-exams'],
    queryFn: async (): Promise<AvailableExam[]> => {
      const { data, error: queryError } = await supabase.rpc('my_exams');
      if (queryError) throw queryError;
      return (data ?? []) as AvailableExam[];
    },
  });

  const start = useMutation({
    mutationFn: async (examId: string) => {
      const { data, error: rpcError } = await supabase.rpc('start_exam', { p_exam: examId });
      if (rpcError) throw rpcError;
      return data as ActiveExam;
    },
    onSuccess: (data) => {
      setError(null);
      if (data.status === 'SUBMITTED') {
        queryClient.invalidateQueries({ queryKey: ['my-exams'] });
        return;
      }
      setActive(data);
      setAnswers(data.answers ?? {});
      setResult(null);
      setIndex(0);
      const started = new Date(data.started_at).getTime();
      const deadline = started + Number(data.duration) * 60_000;
      setSecondsLeft(Math.max(0, Math.round((deadline - Date.now()) / 1000)));
    },
    onError: (err: Error) => setError(err.message),
  });

  const submit = useMutation({
    mutationFn: async () => {
      if (!active) throw new Error('No exam in progress.');
      const { data, error: rpcError } = await supabase.rpc('submit_exam', {
        p_attempt: active.attempt_id,
        p_answers: answers,
      });
      if (rpcError) throw rpcError;
      return data as { score: number; total: number };
    },
    onSuccess: (data) => {
      setResult(data);
      setActive(null);
      queryClient.invalidateQueries({ queryKey: ['my-exams'] });
    },
    onError: (err: Error) => setError(err.message),
  });

  useEffect(() => {
    if (!active) return;
    const timer = setInterval(() => {
      setSecondsLeft((value) => {
        if (value <= 1) {
          clearInterval(timer);
          submit.mutate();
          return 0;
        }
        return value - 1;
      });
    }, 1000);
    return () => clearInterval(timer);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [active]);

  const answered = useMemo(() => Object.keys(answers).length, [answers]);

  if (exams.isLoading) {
    return (
      <div className="flex items-center gap-3 text-sm text-slate-500">
        <Spinner /> Loading examinations…
      </div>
    );
  }

  if (result) {
    return (
      <div className="mx-auto max-w-lg">
        <Card className="space-y-3 text-center">
          <h1 className="text-xl font-black text-slate-900">Examination submitted</h1>
          <p className="text-5xl font-black text-plum">
            {result.score}
            <span className="text-xl text-slate-400"> / {result.total}</span>
          </p>
          <p className="text-sm text-slate-500">Your answers have been recorded.</p>
          <Button onClick={() => { setResult(null); queryClient.invalidateQueries({ queryKey: ['my-exams'] }); }}>
            Back to examinations
          </Button>
        </Card>
      </div>
    );
  }

  if (active) {
    return (
      <div className="mx-auto max-w-3xl space-y-4 pb-28">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div>
            <h1 className="text-lg font-black text-slate-900">{active.title}</h1>
            <p className="text-xs text-slate-400">
              {active.subject ?? '—'} · {answered}/{active.questions.length} answered
            </p>
          </div>
          <span
            className={`flex items-center gap-1.5 rounded-lg px-3 py-1.5 text-sm font-bold ${
              secondsLeft < 60 ? 'bg-rose-100 text-rose-700' : 'bg-slate-100 text-slate-700'
            }`}
          >
            <Clock className="h-4 w-4" /> {clock(secondsLeft)}
          </span>
        </div>

        {error && <Alert tone="error">{error}</Alert>}

        {(() => {
          const question = active.questions[index];
          if (!question) return null;
          return (
            <Card className="space-y-3">
              <p className="text-[11px] font-bold uppercase tracking-wide text-slate-400">
                Question {index + 1} of {active.questions.length}
              </p>
              <p className="text-base font-bold text-slate-900">{question.text}</p>
              <div className="space-y-2">
                {question.options.map((option, optionIndex) => {
                  const value = String(optionIndex);
                  const selected = answers[question.id] === value;
                  return (
                    <label
                      key={optionIndex}
                      className={`flex cursor-pointer items-center gap-3 rounded-lg border px-3 py-2.5 text-sm ${
                        selected
                          ? 'border-plum bg-plum/5 text-plum'
                          : 'border-slate-200 text-slate-700'
                      }`}
                    >
                      <input
                        type="radio"
                        name={question.id}
                        value={value}
                        checked={selected}
                        onChange={() =>
                          setAnswers((prev) => ({ ...prev, [question.id]: value }))
                        }
                      />
                      <span>
                        <strong className="mr-2">{String.fromCharCode(65 + optionIndex)}.</strong>
                        {option}
                      </span>
                    </label>
                  );
                })}
              </div>
            </Card>
          );
        })()}

        <div className="flex items-center justify-between gap-3">
          <Button
            variant="secondary"
            disabled={index === 0}
            onClick={() => setIndex((value) => Math.max(0, value - 1))}
          >
            Previous
          </Button>
          {index < active.questions.length - 1 ? (
            <Button onClick={() => setIndex((value) => Math.min(active.questions.length - 1, value + 1))}>
              Next
            </Button>
          ) : (
            <Button onClick={() => submit.mutate()} loading={submit.isPending}>
              <Send className="h-4 w-4" /> Submit
            </Button>
          )}
        </div>

        <div className="fixed inset-x-0 bottom-0 z-30 border-t border-slate-200 bg-white/95 shadow-[0_-4px_16px_rgba(15,23,42,0.06)] backdrop-blur print:hidden">
          <div className="mx-auto flex max-w-3xl items-center justify-between gap-3 px-4 py-3">
            <div className="flex items-center gap-3">
              <span
                className={`flex items-center gap-1.5 rounded-lg px-3 py-1.5 text-sm font-bold ${
                  secondsLeft < 60 ? 'bg-rose-100 text-rose-700' : 'bg-slate-100 text-slate-700'
                }`}
              >
                <Clock className="h-4 w-4" /> {clock(secondsLeft)}
              </span>
              <span className="text-xs text-slate-400">
                {answered}/{active.questions.length} answered
              </span>
            </div>
            <div className="flex items-center gap-2">
              {Array.from({ length: active.questions.length }).map((_, dotIndex) => (
                <button
                  key={dotIndex}
                  type="button"
                  onClick={() => setIndex(dotIndex)}
                  aria-label={`Go to question ${dotIndex + 1}`}
                  className={`h-2.5 w-2.5 rounded-full ${
                    dotIndex === index
                      ? 'bg-plum'
                      : answers[active.questions[dotIndex]?.id ?? '']
                        ? 'bg-emerald-500'
                        : 'bg-slate-300'
                  }`}
                />
              ))}
            </div>
          </div>
        </div>
      </div>
    );
  }

  return (
    <div className="mx-auto max-w-3xl space-y-6">
      <div>
        <h1 className="text-2xl font-black tracking-tight text-plum">Examinations</h1>
        <p className="mt-1 text-sm text-slate-500">Computer-based tests available to you.</p>
      </div>

      {error && <Alert tone="error">{error}</Alert>}

      {(exams.data ?? []).length === 0 ? (
        <Card>
          <p className="text-sm text-slate-500">
            No examination is available yet. It appears here once the school publishes it.
          </p>
        </Card>
      ) : (
        (exams.data ?? []).map((exam) => (
          <Card key={exam.id} className="flex flex-wrap items-center justify-between gap-3">
            <div>
              <p className="text-sm font-bold text-slate-900">{exam.title}</p>
              <p className="text-xs text-slate-400">
                {exam.job_title
                  ? `${exam.job_title} · `
                  : exam.class_level
                    ? `${exam.class_level} · `
                    : ''}
                {exam.subject ?? '—'} · {exam.questions} questions · {exam.duration} minutes
              </p>
            </div>
            {exam.attempt?.status === 'SUBMITTED' ? (
              <Badge tone="green">
                Score {exam.attempt.score}/{exam.attempt.total}
              </Badge>
            ) : (
              <Button onClick={() => start.mutate(exam.id)} loading={start.isPending}>
                <PlayCircle className="h-4 w-4" />
                {exam.attempt ? 'Continue' : 'Start'}
              </Button>
            )}
          </Card>
        ))
      )}
    </div>
  );
}
