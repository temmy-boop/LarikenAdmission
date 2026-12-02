import { useState, type FormEvent } from 'react';
import { Link } from 'react-router-dom';
import { ArrowLeft, GraduationCap, Mail } from 'lucide-react';
import { supabase } from '@/lib/supabase';
import { env } from '@/lib/env';
import { Alert, Button, Field, Input } from '@/components/ui';

type Step = 'email' | 'code';

export default function Login() {
  const [step, setStep] = useState<Step>('email');
  const [email, setEmail] = useState('');
  const [code, setCode] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  async function sendLink(event: FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError(null);

    const { error: sendError } = await supabase.auth.signInWithOtp({
      email: email.trim(),
      options: {
        shouldCreateUser: true,
        emailRedirectTo: `${env.siteUrl}/auth/callback`,
      },
    });

    setBusy(false);

    if (sendError) {
      setError(sendError.message);
      return;
    }

    setNotice(`We sent a sign-in link and a 6-digit code to ${email.trim()}.`);
    setStep('code');
  }

  async function verifyCode(event: FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError(null);

    const { error: verifyError } = await supabase.auth.verifyOtp({
      email: email.trim(),
      token: code.trim(),
      type: 'email',
    });

    if (verifyError) {
      setBusy(false);
      setError(verifyError.message);
      return;
    }

    // Full page load so the session is picked up by the auth listener.
    window.location.assign('/auth/callback');
  }

  return (
    <div className="flex min-h-screen flex-col bg-slate-50">
      <header className="border-b border-slate-200 bg-white">
        <div className="mx-auto flex h-16 max-w-5xl items-center px-4 sm:px-6">
          <Link to="/" className="inline-flex items-center gap-2 text-sm font-semibold text-slate-500 hover:text-navy">
            <ArrowLeft className="h-4 w-4" />
            Back to portal
          </Link>
        </div>
      </header>

      <main className="flex flex-1 items-center justify-center px-4 py-12">
        <div className="w-full max-w-md">
          <div className="mb-6 flex flex-col items-center text-center">
            <span className="flex h-12 w-12 items-center justify-center rounded-2xl bg-navy text-white">
              <GraduationCap className="h-6 w-6" />
            </span>
            <h1 className="mt-4 text-2xl font-black tracking-tight text-navy">Sign in</h1>
            <p className="mt-1 text-sm text-slate-500">
              Use the email address on your application. No password needed.
            </p>
          </div>

          <div className="rounded-2xl border border-slate-200 bg-white p-6 shadow-sm">
            {error && (
              <div className="mb-4">
                <Alert tone="error">{error}</Alert>
              </div>
            )}

            {notice && (
              <div className="mb-4">
                <Alert tone="success">{notice}</Alert>
              </div>
            )}

            {step === 'email' ? (
              <form onSubmit={sendLink} className="space-y-4">
                <Field label="Email address" htmlFor="email">
                  <div className="relative">
                    <Mail className="pointer-events-none absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-slate-400" />
                    <Input
                      id="email"
                      type="email"
                      required
                      autoComplete="email"
                      placeholder="you@example.com"
                      className="pl-9"
                      value={email}
                      onChange={(event) => setEmail(event.target.value)}
                    />
                  </div>
                </Field>

                <Button type="submit" className="w-full" loading={busy}>
                  Send sign-in link
                </Button>

                <p className="text-center text-xs leading-relaxed text-slate-400">
                  Opening an account is free. The registration PIN is purchased separately
                  when you start an application.
                </p>
              </form>
            ) : (
              <form onSubmit={verifyCode} className="space-y-4">
                <Field
                  label="6-digit code"
                  htmlFor="code"
                  hint="Check your inbox (and spam). The same email also contains a sign-in link."
                >
                  <Input
                    id="code"
                    inputMode="numeric"
                    autoComplete="one-time-code"
                    pattern="[0-9]*"
                    maxLength={6}
                    required
                    placeholder="123456"
                    className="text-center text-lg tracking-[0.4em]"
                    value={code}
                    onChange={(event) => setCode(event.target.value.replace(/\D/g, ''))}
                  />
                </Field>

                <Button type="submit" className="w-full" loading={busy} disabled={code.length !== 6}>
                  Verify and continue
                </Button>

                <button
                  type="button"
                  className="w-full text-center text-xs font-semibold text-slate-500 hover:text-navy"
                  onClick={() => {
                    setStep('email');
                    setCode('');
                    setNotice(null);
                    setError(null);
                  }}
                >
                  Use a different email
                </button>
              </form>
            )}
          </div>

          <p className="mt-6 text-center text-[11px] leading-relaxed text-slate-400">
            Staff accounts are created by the school administrator. If you cannot sign in,
            contact the admissions office.
          </p>
        </div>
      </main>
    </div>
  );
}
