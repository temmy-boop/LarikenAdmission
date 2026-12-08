import { useEffect, useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { Building2, Lock, Plus, Save, Unlock } from 'lucide-react';
import { supabase } from '@/lib/supabase';
import { Alert, Button, Card, Collapsible, Field, Input, Spinner } from '@/components/ui';
import { Flash, type FlashMessage } from '@/components/ui/Flash';
import type { AdmissionSession, SessionStatus } from '@/types/database';

interface StateRow {
  current_session_id: string | null;
  admissions_open: boolean;
}

interface SchoolProfile {
  id: string;
  name: string;
  address: string | null;
  phone: string | null;
  email: string | null;
  tagline: string | null;
}

function toLocalInput(value: string | null): string {
  if (!value) return '';
  const date = new Date(value);
  const pad = (part: number) => String(part).padStart(2, '0');
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}T${pad(
    date.getHours(),
  )}:${pad(date.getMinutes())}`;
}

function fromLocalInput(value: string): string | null {
  return value ? new Date(value).toISOString() : null;
}

function SessionForm({
  item,
  saving,
  onSave,
}: {
  item: AdmissionSession;
  saving: boolean;
  onSave: (patch: Record<string, unknown>) => void;
}) {
  const [form, setForm] = useState({
    name: item.name,
    status: item.status,
    form_prefix: item.form_prefix,
    pin_price: String(item.pin_price),
    application_fee: String(item.application_fee),
    admission_fee: String(item.admission_fee ?? 0),
    exam_date: item.exam_date ?? '',
    opens_at: toLocalInput(item.opens_at),
    closes_at: toLocalInput(item.closes_at),
  });

  function set<K extends keyof typeof form>(key: K, value: (typeof form)[K]) {
    setForm((current) => ({ ...current, [key]: value }));
  }

  function submit() {
    onSave({
      id: item.id,
      name: form.name,
      status: form.status,
      form_prefix: form.form_prefix,
      pin_price: Number(form.pin_price || 0),
      application_fee: Number(form.application_fee || 0),
      admission_fee: Number(form.admission_fee || 0),
      exam_date: form.exam_date || null,
      opens_at: fromLocalInput(form.opens_at),
      closes_at: fromLocalInput(form.closes_at),
    });
  }

  return (
    <div className="space-y-5">
      <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
        <Field label="Session name" htmlFor={`name-${item.id}`}>
          <Input
            id={`name-${item.id}`}
            value={form.name}
            onChange={(event) => set('name', event.target.value)}
          />
        </Field>

        <Field label="Status" htmlFor={`status-${item.id}`}>
          <select
            id={`status-${item.id}`}
            className="h-11 w-full rounded-lg border border-slate-200 bg-white px-3 text-sm"
            value={form.status}
            onChange={(event) => set('status', event.target.value as SessionStatus)}
          >
            {['DRAFT', 'OPEN', 'CLOSED', 'LOCKED'].map((status) => (
              <option key={status} value={status}>
                {status}
              </option>
            ))}
          </select>
        </Field>

        <Field label="Form prefix" htmlFor={`prefix-${item.id}`}>
          <Input
            id={`prefix-${item.id}`}
            value={form.form_prefix}
            onChange={(event) => set('form_prefix', event.target.value.toUpperCase())}
          />
        </Field>

        <Field label="Exam date" htmlFor={`exam-${item.id}`}>
          <Input
            id={`exam-${item.id}`}
            type="date"
            value={form.exam_date}
            onChange={(event) => set('exam_date', event.target.value)}
          />
        </Field>
      </div>

      <div className="grid gap-4 sm:grid-cols-3">
        <Field label="PIN / card price (₦)" htmlFor={`pin-${item.id}`}>
          <Input
            id={`pin-${item.id}`}
            type="number"
            min={0}
            value={form.pin_price}
            onChange={(event) => set('pin_price', event.target.value)}
          />
        </Field>

        <Field label="Application fee (₦)" htmlFor={`fee-${item.id}`}>
          <Input
            id={`fee-${item.id}`}
            type="number"
            min={0}
            value={form.application_fee}
            onChange={(event) => set('application_fee', event.target.value)}
          />
        </Field>

        <Field
          label="Admission / acceptance fee (₦)"
          htmlFor={`admission-${item.id}`}
          hint="Shown on the admission letter."
        >
          <Input
            id={`admission-${item.id}`}
            type="number"
            min={0}
            value={form.admission_fee}
            onChange={(event) => set('admission_fee', event.target.value)}
          />
        </Field>
      </div>

      <div className="grid gap-4 sm:grid-cols-2">
        <Field label="Applications open (optional)" htmlFor={`opens-${item.id}`}>
          <Input
            id={`opens-${item.id}`}
            type="datetime-local"
            value={form.opens_at}
            onChange={(event) => set('opens_at', event.target.value)}
          />
        </Field>
        <Field label="Applications close (optional)" htmlFor={`closes-${item.id}`}>
          <Input
            id={`closes-${item.id}`}
            type="datetime-local"
            value={form.closes_at}
            onChange={(event) => set('closes_at', event.target.value)}
          />
        </Field>
      </div>

      <div className="flex justify-end">
        <Button onClick={submit} loading={saving}>
          <Save className="h-4 w-4" /> Save session
        </Button>
      </div>
    </div>
  );
}

function NewSession({ creating, onCreate }: { creating: boolean; onCreate: (payload: Record<string, unknown>) => void }) {
  const [form, setForm] = useState({
    name: '',
    form_prefix: 'LAR',
    status: 'DRAFT' as SessionStatus,
    pin_price: '0',
    application_fee: '0',
    admission_fee: '0',
    exam_date: '',
  });

  function submit() {
    if (!form.name.trim()) return;
    onCreate({
      name: form.name.trim(),
      form_prefix: form.form_prefix.trim() || 'LAR',
      status: form.status,
      pin_price: Number(form.pin_price || 0),
      application_fee: Number(form.application_fee || 0),
      admission_fee: Number(form.admission_fee || 0),
      exam_date: form.exam_date || null,
    });
  }

  return (
    <div className="space-y-5">
      <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
        <Field label="Session name" htmlFor="new-session-name" hint="e.g. 2027/2028">
          <Input
            id="new-session-name"
            placeholder="2027/2028"
            value={form.name}
            onChange={(event) => setForm({ ...form, name: event.target.value })}
          />
        </Field>
        <Field label="Form prefix" htmlFor="new-session-prefix">
          <Input
            id="new-session-prefix"
            value={form.form_prefix}
            onChange={(event) => setForm({ ...form, form_prefix: event.target.value.toUpperCase() })}
          />
        </Field>
        <Field label="Exam date" htmlFor="new-session-exam">
          <Input
            id="new-session-exam"
            type="date"
            value={form.exam_date}
            onChange={(event) => setForm({ ...form, exam_date: event.target.value })}
          />
        </Field>
        <Field label="Status" htmlFor="new-session-status">
          <select
            id="new-session-status"
            className="h-11 w-full rounded-lg border border-slate-200 bg-white px-3 text-sm"
            value={form.status}
            onChange={(event) => setForm({ ...form, status: event.target.value as SessionStatus })}
          >
            {['DRAFT', 'OPEN', 'CLOSED', 'LOCKED'].map((status) => (
              <option key={status} value={status}>
                {status}
              </option>
            ))}
          </select>
        </Field>
      </div>

      <div className="grid gap-4 sm:grid-cols-3">
        <Field label="PIN / card price (₦)" htmlFor="new-session-pin">
          <Input
            id="new-session-pin"
            type="number"
            min={0}
            value={form.pin_price}
            onChange={(event) => setForm({ ...form, pin_price: event.target.value })}
          />
        </Field>
        <Field label="Application fee (₦)" htmlFor="new-session-app">
          <Input
            id="new-session-app"
            type="number"
            min={0}
            value={form.application_fee}
            onChange={(event) => setForm({ ...form, application_fee: event.target.value })}
          />
        </Field>
        <Field label="Admission / acceptance fee (₦)" htmlFor="new-session-admission">
          <Input
            id="new-session-admission"
            type="number"
            min={0}
            value={form.admission_fee}
            onChange={(event) => setForm({ ...form, admission_fee: event.target.value })}
          />
        </Field>
      </div>

      <div className="flex justify-end">
        <Button onClick={submit} loading={creating} disabled={!form.name.trim()}>
          <Plus className="h-4 w-4" /> Create session
        </Button>
      </div>
    </div>
  );
}

function SchoolProfileCard({
  profile,
  saving,
  onSave,
}: {
  profile: SchoolProfile;
  saving: boolean;
  onSave: (payload: Record<string, unknown>) => void;
}) {
  const [form, setForm] = useState({
    name: profile.name,
    address: profile.address ?? '',
    phone: profile.phone ?? '',
    email: profile.email ?? '',
    tagline: profile.tagline ?? '',
  });

  useEffect(() => {
    setForm({
      name: profile.name,
      address: profile.address ?? '',
      phone: profile.phone ?? '',
      email: profile.email ?? '',
      tagline: profile.tagline ?? '',
    });
  }, [profile]);

  return (
    <Card className="space-y-4">
      <div className="flex items-center gap-3">
        <span className="flex h-10 w-10 items-center justify-center rounded-xl bg-plum/10 text-plum">
          <Building2 className="h-5 w-5" />
        </span>
        <div>
          <h2 className="text-sm font-black text-slate-900">School profile</h2>
          <p className="text-xs text-slate-500">
            Used on the landing page, admission letters and result slips.
          </p>
        </div>
      </div>

      <div className="grid gap-4 sm:grid-cols-2">
        <Field label="School name" htmlFor="school-name">
          <Input
            id="school-name"
            value={form.name}
            onChange={(event) => setForm({ ...form, name: event.target.value })}
          />
        </Field>
        <Field label="Tagline" htmlFor="school-tagline">
          <Input
            id="school-tagline"
            placeholder="Cambridge International School"
            value={form.tagline}
            onChange={(event) => setForm({ ...form, tagline: event.target.value })}
          />
        </Field>
        <Field label="Phone" htmlFor="school-phone">
          <Input
            id="school-phone"
            value={form.phone}
            onChange={(event) => setForm({ ...form, phone: event.target.value })}
          />
        </Field>
        <Field label="Email" htmlFor="school-email">
          <Input
            id="school-email"
            type="email"
            value={form.email}
            onChange={(event) => setForm({ ...form, email: event.target.value })}
          />
        </Field>
        <div className="sm:col-span-2">
          <Field label="School address" htmlFor="school-address">
            <Input
              id="school-address"
              value={form.address}
              onChange={(event) => setForm({ ...form, address: event.target.value })}
            />
          </Field>
        </div>
      </div>

      <div className="flex justify-end">
        <Button onClick={() => onSave(form)} loading={saving}>
          <Save className="h-4 w-4" /> Save school profile
        </Button>
      </div>
    </Card>
  );
}

export default function Sessions() {
  const queryClient = useQueryClient();
  const [flash, setFlash] = useState<FlashMessage | null>(null);

  const schoolId = useQuery({
    queryKey: ['admin', 'my-school-id'],
    queryFn: async (): Promise<string | null> => {
      const { data, error } = await supabase.rpc('my_school_id');
      if (error) throw error;
      return (data as string | null) ?? null;
    },
  });

  const sessions = useQuery({
    queryKey: ['admin', 'sessions'],
    queryFn: async (): Promise<AdmissionSession[]> => {
      const { data, error } = await supabase
        .from('sessions')
        .select('*')
        .order('created_at', { ascending: false });
      if (error) throw error;
      return (data ?? []) as AdmissionSession[];
    },
  });

  const state = useQuery({
    queryKey: ['admin', 'school-state', schoolId.data],
    enabled: schoolId.isSuccess,
    queryFn: async (): Promise<StateRow | null> => {
      if (!schoolId.data) {
        const { data, error } = await supabase
          .from('portal_state')
          .select('current_session_id, admissions_open')
          .eq('id', 1)
          .maybeSingle();
        if (error) throw error;
        return data as StateRow | null;
      }

      const { data, error } = await supabase
        .from('school_state')
        .select('current_session_id, admissions_open')
        .eq('school_id', schoolId.data)
        .maybeSingle();
      if (error) throw error;
      return data as StateRow | null;
    },
  });

  const profile = useQuery({
    queryKey: ['admin', 'school-profile', schoolId.data],
    enabled: Boolean(schoolId.data),
    queryFn: async (): Promise<SchoolProfile | null> => {
      const { data, error } = await supabase
        .from('schools')
        .select('id, name, address, phone, email, tagline')
        .eq('id', schoolId.data)
        .maybeSingle();
      if (error) throw error;
      return data as SchoolProfile | null;
    },
  });

  function invalidatePortal() {
    queryClient.invalidateQueries({ queryKey: ['admin', 'sessions'] });
    queryClient.invalidateQueries({ queryKey: ['admin', 'portal'] });
    queryClient.invalidateQueries({ queryKey: ['admin', 'school-state'] });
    queryClient.invalidateQueries({ queryKey: ['portal-state'] });
    queryClient.invalidateQueries({ queryKey: ['session'] });
    queryClient.invalidateQueries({ queryKey: ['school-context'] });
  }

  const save = useMutation({
    mutationFn: async (payload: Record<string, unknown>) => {
      const { error } = await supabase.rpc('admin_save_session', { p: payload });
      if (error) throw error;
    },
    onSuccess: () => {
      invalidatePortal();
      setFlash({ tone: 'success', text: 'Session saved.' });
    },
    onError: (error: Error) => setFlash({ tone: 'error', text: error.message }),
  });

  const create = useMutation({
    mutationFn: async (payload: Record<string, unknown>) => {
      const { error } = await supabase.rpc('admin_save_session', { p: payload });
      if (error) throw error;
    },
    onSuccess: () => {
      invalidatePortal();
      setFlash({ tone: 'success', text: 'New session created.' });
    },
    onError: (error: Error) => setFlash({ tone: 'error', text: error.message }),
  });

  const setCurrent = useMutation({
    mutationFn: async (id: string) => {
      const { error } = await supabase.rpc('admin_set_current_session', { p_session: id });
      if (error) throw error;
    },
    onSuccess: () => {
      invalidatePortal();
      setFlash({ tone: 'success', text: 'Current session updated.' });
    },
    onError: (error: Error) => setFlash({ tone: 'error', text: error.message }),
  });

  const toggleAdmissions = useMutation({
    mutationFn: async (open: boolean) => {
      const { error } = await supabase.rpc('admin_set_admissions_open', { p_open: open });
      if (error) throw error;
    },
    onSuccess: (_data, open) => {
      invalidatePortal();
      setFlash({ tone: 'success', text: open ? 'Admissions opened.' : 'Admissions closed.' });
    },
    onError: (error: Error) => setFlash({ tone: 'error', text: error.message }),
  });

  const saveProfile = useMutation({
    mutationFn: async (payload: Record<string, unknown>) => {
      const { error } = await supabase.rpc('admin_save_school_profile', {
        p: { ...payload, school_id: schoolId.data },
      });
      if (error) throw error;
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['admin', 'school-profile'] });
      queryClient.invalidateQueries({ queryKey: ['school-context'] });
      queryClient.invalidateQueries({ queryKey: ['settings'] });
      setFlash({ tone: 'success', text: 'School profile updated.' });
    },
    onError: (error: Error) => setFlash({ tone: 'error', text: error.message }),
  });

  if (sessions.isLoading || schoolId.isLoading || state.isLoading) {
    return (
      <div className="flex items-center gap-3 text-sm text-slate-500">
        <Spinner /> Loading sessions…
      </div>
    );
  }

  const open = state.data?.admissions_open ?? false;
  const currentSessionId = state.data?.current_session_id ?? null;

  return (
    <div className="mx-auto max-w-5xl space-y-6">
      <Flash message={flash} onDone={() => setFlash(null)} />

      <div className="flex flex-wrap items-end justify-between gap-3">
        <div>
          <h1 className="text-2xl font-black tracking-tight text-plum">Admission sessions</h1>
          <p className="mt-1 text-sm text-slate-500">
            Set the current session and its PIN, application and admission fees.
          </p>
        </div>
        <Button
          variant={open ? 'danger' : 'primary'}
          onClick={() => toggleAdmissions.mutate(!open)}
          loading={toggleAdmissions.isPending}
        >
          {open ? <Lock className="h-4 w-4" /> : <Unlock className="h-4 w-4" />}
          {open ? 'Close admissions' : 'Open admissions'}
        </Button>
      </div>

      {(sessions.isError || state.isError) && (
        <Alert tone="error" title="Could not load sessions">
          {(sessions.error as Error | null)?.message ?? (state.error as Error | null)?.message}
        </Alert>
      )}

      {profile.data && (
        <SchoolProfileCard
          profile={profile.data}
          saving={saveProfile.isPending}
          onSave={(payload) => saveProfile.mutate(payload)}
        />
      )}

      <Collapsible title="Create a new session" subtitle="Start next year's admissions">
        <NewSession creating={create.isPending} onCreate={(payload) => create.mutate(payload)} />
      </Collapsible>

      {sessions.data?.map((item) => {
        const isCurrent = currentSessionId === item.id;
        return (
          <Collapsible
            key={item.id}
            title={item.name}
            subtitle={`${item.status}${isCurrent ? ' · current session' : ''}${
              item.exam_date ? ` · exam ${item.exam_date}` : ''
            }`}
            defaultOpen={isCurrent}
          >
            <div className="space-y-4">
              {!isCurrent && (
                <div className="flex justify-end">
                  <Button
                    variant="secondary"
                    size="sm"
                    onClick={() => setCurrent.mutate(item.id)}
                    loading={setCurrent.isPending}
                  >
                    Make current
                  </Button>
                </div>
              )}

              <SessionForm
                item={item}
                saving={save.isPending}
                onSave={(patch) => save.mutate(patch)}
              />
            </div>
          </Collapsible>
        );
      })}
    </div>
  );
}
