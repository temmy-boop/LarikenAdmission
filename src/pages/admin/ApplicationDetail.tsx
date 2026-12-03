import { useState } from 'react';
import { Link, useParams } from 'react-router-dom';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { ArrowLeft, CheckCircle2, GraduationCap } from 'lucide-react';
import { supabase } from '@/lib/supabase';
import { Alert, Badge, Button, Card, Spinner } from '@/components/ui';

type App = Record<string, unknown> & {
  id: string;
  application_no: string;
  exam_no: string | null;
  status: string;
  proposed_class: string;
};

const SECTIONS: { title: string; fields: [string, string][] }[] = [
  {
    title: 'Candidate',
    fields: [
      ['surname', 'Surname'],
      ['first_name', 'First name'],
      ['middle_name', 'Other name'],
      ['gender', 'Gender'],
      ['date_of_birth', 'Date of birth'],
      ['place_of_birth', 'Place of birth'],
      ['nationality', 'Nationality'],
      ['religion', 'Religion'],
      ['state_of_origin', 'State of origin'],
      ['lga', 'Local government'],
      ['phone', 'Phone'],
      ['email', 'Email'],
      ['address', 'Address'],
      ['sibling_in_college', 'Sibling in college'],
    ],
  },
  {
    title: 'Admission',
    fields: [
      ['proposed_class', 'Class applied for'],
      ['exam_centre', 'Examination centre'],
      ['principal_contact', 'Head teacher contact'],
      ['favourite_subject', 'Favourite subject'],
      ['academic_rating', 'Academic rating'],
      ['awards', 'Awards'],
      ['suspension_details', 'Suspension history'],
      ['declaration_name', 'Signed by'],
    ],
  },
  {
    title: 'Mother',
    fields: [
      ['mother_title', 'Title'],
      ['mother_name', 'Name'],
      ['mother_phone', 'Phone'],
      ['mother_email', 'Email'],
      ['mother_occupation', 'Occupation'],
      ['mother_employer', 'Employer'],
    ],
  },
  {
    title: 'Father',
    fields: [
      ['father_title', 'Title'],
      ['father_name', 'Name'],
      ['father_phone', 'Phone'],
      ['father_email', 'Email'],
      ['father_occupation', 'Occupation'],
      ['father_employer', 'Employer'],
    ],
  },
  {
    title: 'Sponsor',
    fields: [
      ['sponsor', 'Sponsored by'],
      ['sponsor_other', 'Other sponsor'],
    ],
  },
];

function display(value: unknown): string {
  if (value === null || value === undefined || value === '') return '—';
  if (Array.isArray(value)) return value.length ? `${value.length} record(s)` : '—';
  return String(value);
}

export default function ApplicationDetail() {
  const { id = '' } = useParams();
  const queryClient = useQueryClient();
  const [error, setError] = useState<string | null>(null);
  const [result, setResult] = useState<{ admission_no: string; class: string } | null>(null);

  const app = useQuery({
    queryKey: ['admin', 'application', id],
    queryFn: async (): Promise<App> => {
      const { data, error: queryError } = await supabase
        .from('applications')
        .select('*')
        .eq('id', id)
        .maybeSingle();
      if (queryError) throw queryError;
      if (!data) throw new Error('Application not found.');
      return data as App;
    },
  });

  const setStatus = useMutation({
    mutationFn: async (next: string) => {
      const { error: rpcError } = await supabase.rpc('admin_set_application_status', {
        p_id: id,
        p_status: next,
      });
      if (rpcError) throw rpcError;
    },
    onSuccess: () => queryClient.invalidateQueries({ queryKey: ['admin', 'application', id] }),
    onError: (err: Error) => setError(err.message),
  });

  const admit = useMutation({
    mutationFn: async () => {
      const { data, error: rpcError } = await supabase.rpc('admin_admit_application', {
        p_id: id,
        p: { class: app.data?.proposed_class },
      });
      if (rpcError) throw rpcError;
      return data as { admission_no: string; class: string };
    },
    onSuccess: (data) => {
      setResult(data);
      queryClient.invalidateQueries({ queryKey: ['admin', 'application', id] });
      queryClient.invalidateQueries({ queryKey: ['admin', 'applications'] });
      supabase.functions
        .invoke('send-admission-notice', { body: { application_id: id } })
        .catch(() => {
          /* The letter is still available; the notice can be resent. */
        });
    },
    onError: (err: Error) => setError(err.message),
  });

  if (app.isLoading) {
    return (
      <div className="flex items-center gap-3 text-sm text-slate-500">
        <Spinner /> Loading application…
      </div>
    );
  }

  if (app.isError || !app.data) {
    return <Alert tone="error">{(app.error as Error)?.message ?? 'Application not found.'}</Alert>;
  }

  const data = app.data;
  const canAdmit = !['ADMITTED', 'REJECTED', 'NOT_ADMITTED'].includes(data.status);

  return (
    <div className="mx-auto max-w-4xl space-y-6">
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div>
          <Link
            to="/admin/applications"
            className="inline-flex items-center gap-1 text-xs font-bold text-slate-500 hover:text-plum"
          >
            <ArrowLeft className="h-3.5 w-3.5" /> All applications
          </Link>
          <h1 className="mt-1 text-2xl font-black tracking-tight text-plum">
            {String(data.surname)} {String(data.first_name)}
          </h1>
          <p className="mt-1 text-sm text-slate-500">
            <span className="font-mono font-bold">{data.application_no}</span> · exam{' '}
            <span className="font-mono">{data.exam_no ?? '—'}</span> · {String(data.proposed_class)}
          </p>
        </div>
        <Badge tone={data.status === 'ADMITTED' ? 'green' : 'blue'}>{data.status}</Badge>
      </div>

      {error && <Alert tone="error">{error}</Alert>}

      {result && (
        <Alert tone="success" title="Admitted">
          <span className="flex flex-wrap items-center gap-2">
            <CheckCircle2 className="h-4 w-4" />
            Admission number <strong className="font-mono">{result.admission_no}</strong> · class{' '}
            {result.class}. The applicant&apos;s account is now a student account.
          </span>
        </Alert>
      )}

      <Card className="flex flex-wrap items-end gap-4">
        <div>
          <p className="text-xs font-bold uppercase tracking-wide text-slate-400">Decision</p>
          <div className="mt-1 flex flex-wrap items-center gap-2">
            <select
              className="h-10 rounded-lg border border-slate-200 bg-white px-3 text-sm"
              value={data.status}
              onChange={(event) => setStatus.mutate(event.target.value)}
            >
              {['SUBMITTED', 'UNDER_REVIEW', 'APPROVED', 'REJECTED', 'NOT_ADMITTED'].map((s) => (
                <option key={s} value={s}>
                  {s.replace('_', ' ')}
                </option>
              ))}
              {data.status === 'ADMITTED' && <option value="ADMITTED">ADMITTED</option>}
            </select>

            <Button
              onClick={() => admit.mutate()}
              loading={admit.isPending}
              disabled={!canAdmit}
            >
              <GraduationCap className="h-4 w-4" /> Admit as student
            </Button>
          </div>
        </div>
        <p className="max-w-sm text-xs leading-relaxed text-slate-400">
          Admitting creates the student record, assigns an admission number and upgrades the
          applicant&apos;s account. It cannot be undone from here.
        </p>
        {data.status === 'ADMITTED' && (
          <Link
            to={`/letter/${encodeURIComponent(data.application_no)}`}
            className="inline-flex h-10 items-center rounded-lg border border-plum px-4 text-sm font-bold text-plum"
          >
            Open admission letter
          </Link>
        )}
      </Card>

      {SECTIONS.map((section) => (
        <Card key={section.title} className="space-y-3">
          <h2 className="text-sm font-bold text-slate-900">{section.title}</h2>
          <dl className="grid gap-x-6 gap-y-2 text-sm sm:grid-cols-2">
            {section.fields.map(([key, label]) => (
              <div key={key} className="flex justify-between gap-3 border-b border-slate-50 pb-1.5">
                <dt className="text-slate-500">{label}</dt>
                <dd className="text-right font-medium text-slate-800">{display(data[key])}</dd>
              </div>
            ))}
          </dl>
        </Card>
      ))}
    </div>
  );
}
