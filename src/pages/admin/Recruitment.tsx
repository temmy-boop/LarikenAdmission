import { useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import {
  ArrowRight,
  Briefcase,
  ClipboardCheck,
  Save,
  Trash2,
  UserPlus,
} from 'lucide-react';
import { supabase } from '@/lib/supabase';
import { Alert, Badge, Button, Card, Field, Input, Spinner } from '@/components/ui';
import { Flash, type FlashMessage } from '@/components/ui/Flash';

interface JobOpening {
  id: string;
  title: string;
  department: string | null;
  employment_type: string;
  description: string | null;
  requirements: string | null;
  closes_at: string | null;
  status: string;
  created_at: string;
}

interface Attempt {
  score: number | null;
  total: number | null;
  status: string;
  submitted_at: string | null;
}

interface Applicant {
  id: string;
  full_name: string;
  email: string;
  phone: string | null;
  status: string;
  created_at: string;
  exam_attempts: Attempt[] | null;
}

const EMPLOYMENT_TYPES = ['Teaching', 'Non-teaching', 'Administrative'] as const;

const CANDIDATE_STATUSES = [
  'INVITED',
  'TESTED',
  'SHORTLISTED',
  'INTERVIEW',
  'OFFERED',
  'HIRED',
  'REJECTED',
] as const;

const STATUS_LABELS: Record<string, string> = {
  INVITED: 'Invited',
  TESTED: 'Tested',
  SHORTLISTED: 'Shortlisted',
  INTERVIEW: 'Interview',
  OFFERED: 'Offered',
  HIRED: 'Hired',
  REJECTED: 'Rejected',
};

function bestAttempt(applicant: Applicant): Attempt | null {
  const done = (applicant.exam_attempts ?? []).filter((attempt) => attempt.status === 'SUBMITTED');
  if (done.length === 0) return null;
  return done.reduce((best, current) =>
    (current.score ?? 0) > (best.score ?? 0) ? current : best,
  );
}

export default function Recruitment() {
  const queryClient = useQueryClient();
  const [flash, setFlash] = useState<FlashMessage | null>(null);
  const [error, setError] = useState<string | null>(null);

  const [editingJob, setEditingJob] = useState<JobOpening | null>(null);
  const [jobForm, setJobForm] = useState({
    title: '',
    department: '',
    employment_type: 'Teaching',
    description: '',
    requirements: '',
    closes_at: '',
    status: 'Draft',
  });

  const [selectedJob, setSelectedJob] = useState('');
  const [invite, setInvite] = useState({ full_name: '', email: '', phone: '' });

  const jobs = useQuery({
    queryKey: ['admin', 'jobs'],
    queryFn: async (): Promise<JobOpening[]> => {
      const { data, error: queryError } = await supabase
        .from('job_openings')
        .select(
          'id, title, department, employment_type, description, requirements, closes_at, status, created_at',
        )
        .order('created_at', { ascending: false });
      if (queryError) throw queryError;
      return (data ?? []) as JobOpening[];
    },
  });

  useEffect(() => {
    const first = jobs.data?.[0];
    if (!selectedJob && first) {
      setSelectedJob(first.id);
    }
  }, [jobs.data, selectedJob]);

  const applicants = useQuery({
    queryKey: ['admin', 'job-applicants', selectedJob],
    enabled: Boolean(selectedJob),
    queryFn: async (): Promise<Applicant[]> => {
      const { data, error: queryError } = await supabase
        .from('job_applications')
        .select(
          'id, full_name, email, phone, status, created_at, exam_attempts(score, total, status, submitted_at)',
        )
        .eq('job_opening_id', selectedJob)
        .order('created_at', { ascending: false });
      if (queryError) throw queryError;
      return (data ?? []) as unknown as Applicant[];
    },
  });

  const saveJob = useMutation({
    mutationFn: async () => {
      const { error: rpcError } = await supabase.rpc('admin_save_job', {
        p: {
          id: editingJob?.id ?? null,
          title: jobForm.title,
          department: jobForm.department,
          employment_type: jobForm.employment_type,
          description: jobForm.description,
          requirements: jobForm.requirements,
          closes_at: jobForm.closes_at,
          status: jobForm.status,
        },
      });
      if (rpcError) throw rpcError;
    },
    onSuccess: () => {
      setError(null);
      setFlash({ tone: 'success', text: editingJob ? 'Vacancy updated.' : 'Vacancy created.' });
      setEditingJob(null);
      setJobForm({
        title: '',
        department: '',
        employment_type: 'Teaching',
        description: '',
        requirements: '',
        closes_at: '',
        status: 'Draft',
      });
      queryClient.invalidateQueries({ queryKey: ['admin', 'jobs'] });
    },
    onError: (err: Error) => setError(err.message),
  });

  const deleteJob = useMutation({
    mutationFn: async (id: string) => {
      const { error: rpcError } = await supabase.rpc('admin_delete_job', { p_id: id });
      if (rpcError) throw rpcError;
    },
    onSuccess: () => {
      setFlash({ tone: 'success', text: 'Vacancy deleted.' });
      setSelectedJob('');
      queryClient.invalidateQueries({ queryKey: ['admin', 'jobs'] });
    },
    onError: (err: Error) => setError(err.message),
  });

  const inviteCandidate = useMutation({
    mutationFn: async () => {
      const payload = {
        job_opening_id: selectedJob,
        full_name: invite.full_name.trim(),
        email: invite.email.trim(),
        phone: invite.phone.trim(),
      };

      const { data, error: fnError } = await supabase.functions.invoke(
        'invite-job-candidate',
        { body: payload },
      );

      if (!fnError && data) {
        const result = data as {
          error?: string;
          email_sent?: boolean;
          email_error?: string | null;
          application?: { full_name: string };
        };
        if (result.error) throw new Error(result.error);
        return {
          emailed: Boolean(result.email_sent),
          emailError: result.email_error ?? null,
          name: result.application?.full_name ?? payload.full_name,
        };
      }

      // Fallback: still save the candidate even if the email function is down.
      const { data: application, error: rpcError } = await supabase.rpc(
        'admin_invite_job_candidate',
        { p: payload },
      );
      if (rpcError) throw rpcError;
      return {
        emailed: false,
        emailError: fnError?.message ?? 'Email could not be sent.',
        name: (application as { full_name?: string } | null)?.full_name ?? payload.full_name,
      };
    },
    onSuccess: (result) => {
      setError(null);
      setFlash(
        result.emailed
          ? { tone: 'success', text: `Invitation emailed to ${result.name}.` }
          : {
              tone: 'warning',
              text: `${result.name} was saved, but the email failed (${result.emailError}). Ask them to sign in at /login with their email.`,
            },
      );
      setInvite({ full_name: '', email: '', phone: '' });
      queryClient.invalidateQueries({ queryKey: ['admin', 'job-applicants', selectedJob] });
    },
    onError: (err: Error) => setError(err.message),
  });

  const updateStatus = useMutation({
    mutationFn: async ({ id, status }: { id: string; status: string }) => {
      const { error: rpcError } = await supabase.rpc('admin_update_job_application', {
        p_id: id,
        p_status: status,
      });
      if (rpcError) throw rpcError;
    },
    onSuccess: () => {
      setFlash({ tone: 'success', text: 'Candidate updated.' });
      queryClient.invalidateQueries({ queryKey: ['admin', 'job-applicants', selectedJob] });
    },
    onError: (err: Error) => setError(err.message),
  });

  function startEdit(job: JobOpening) {
    setEditingJob(job);
    setJobForm({
      title: job.title,
      department: job.department ?? '',
      employment_type: job.employment_type,
      description: job.description ?? '',
      requirements: job.requirements ?? '',
      closes_at: job.closes_at ?? '',
      status: job.status,
    });
  }

  if (jobs.isLoading) {
    return (
      <div className="flex items-center gap-3 text-sm text-slate-500">
        <Spinner /> Loading recruitment…
      </div>
    );
  }

  return (
    <div className="mx-auto max-w-5xl space-y-6">
      <Flash message={flash} onDone={() => setFlash(null)} />

      <div>
        <h1 className="flex items-center gap-2 text-2xl font-black tracking-tight text-plum">
          <Briefcase className="h-6 w-6" /> Recruitment
        </h1>
        <p className="mt-1 text-sm text-slate-500">
          Create a vacancy, invite candidates by email, then attach a CBT paper to it.
        </p>
      </div>

      {error && <Alert tone="error">{error}</Alert>}

      <Card className="space-y-4">
        <div className="flex flex-wrap items-start justify-between gap-3">
          <div>
            <h2 className="text-sm font-bold text-slate-900">
              {editingJob ? `Edit vacancy: ${editingJob.title}` : 'New vacancy'}
            </h2>
            <p className="text-xs text-slate-400">Open a vacancy before inviting candidates.</p>
          </div>
          <Link
            to="/admin/cbt"
            className="inline-flex items-center gap-1.5 text-xs font-bold text-plum hover:underline"
          >
            <ClipboardCheck className="h-4 w-4" /> Create a recruitment test
            <ArrowRight className="h-3.5 w-3.5" />
          </Link>
        </div>

        <div className="grid gap-4 sm:grid-cols-3">
          <Field label="Job title" htmlFor="job-title">
            <Input
              id="job-title"
              value={jobForm.title}
              onChange={(event) => setJobForm({ ...jobForm, title: event.target.value })}
              placeholder="Subject Teacher — Mathematics"
            />
          </Field>
          <Field label="Department" htmlFor="job-department">
            <Input
              id="job-department"
              value={jobForm.department}
              onChange={(event) => setJobForm({ ...jobForm, department: event.target.value })}
              placeholder="Science"
            />
          </Field>
          <Field label="Type" htmlFor="job-type">
            <select
              id="job-type"
              className="h-11 w-full rounded-lg border border-slate-200 bg-white px-3 text-sm"
              value={jobForm.employment_type}
              onChange={(event) =>
                setJobForm({ ...jobForm, employment_type: event.target.value })
              }
            >
              {EMPLOYMENT_TYPES.map((type) => (
                <option key={type} value={type}>{type}</option>
              ))}
            </select>
          </Field>
          <Field label="Closes" htmlFor="job-closes">
            <Input
              id="job-closes"
              type="date"
              value={jobForm.closes_at}
              onChange={(event) => setJobForm({ ...jobForm, closes_at: event.target.value })}
            />
          </Field>
          <Field label="Status" htmlFor="job-status">
            <select
              id="job-status"
              className="h-11 w-full rounded-lg border border-slate-200 bg-white px-3 text-sm"
              value={jobForm.status}
              onChange={(event) => setJobForm({ ...jobForm, status: event.target.value })}
            >
              {['Draft', 'Open', 'Closed'].map((status) => (
                <option key={status} value={status}>{status}</option>
              ))}
            </select>
          </Field>
        </div>

        <Field label="Description" htmlFor="job-description">
          <textarea
            id="job-description"
            rows={2}
            className="w-full rounded-lg border border-slate-200 bg-white px-3 py-2 text-sm"
            value={jobForm.description}
            onChange={(event) => setJobForm({ ...jobForm, description: event.target.value })}
            placeholder="What the role involves."
          />
        </Field>
        <Field label="Requirements" htmlFor="job-requirements">
          <textarea
            id="job-requirements"
            rows={2}
            className="w-full rounded-lg border border-slate-200 bg-white px-3 py-2 text-sm"
            value={jobForm.requirements}
            onChange={(event) => setJobForm({ ...jobForm, requirements: event.target.value })}
            placeholder="Qualifications and experience."
          />
        </Field>

        <div className="flex flex-wrap gap-2">
          <Button onClick={() => saveJob.mutate()} loading={saveJob.isPending}>
            <Save className="h-4 w-4" /> {editingJob ? 'Save vacancy' : 'Create vacancy'}
          </Button>
          {editingJob && (
            <Button
              variant="ghost"
              onClick={() => {
                setEditingJob(null);
                setJobForm({
                  title: '',
                  department: '',
                  employment_type: 'Teaching',
                  description: '',
                  requirements: '',
                  closes_at: '',
                  status: 'Draft',
                });
              }}
            >
              Cancel
            </Button>
          )}
        </div>

        {jobs.data && jobs.data.length > 0 && (
          <div className="overflow-x-auto rounded-xl border border-slate-200">
            <table className="w-full min-w-[560px] text-left text-sm">
              <thead className="bg-slate-50 text-xs uppercase tracking-wide text-slate-400">
                <tr>
                  <th className="px-4 py-2 font-bold">Vacancy</th>
                  <th className="px-4 py-2 font-bold">Type</th>
                  <th className="px-4 py-2 font-bold">Closes</th>
                  <th className="px-4 py-2 font-bold">Status</th>
                  <th className="px-4 py-2 font-bold" />
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100">
                {jobs.data.map((job) => (
                  <tr key={job.id}>
                    <td className="px-4 py-3">
                      <button
                        type="button"
                        onClick={() => setSelectedJob(job.id)}
                        className={`text-left font-semibold ${
                          selectedJob === job.id ? 'text-plum' : 'text-slate-900 hover:text-plum'
                        }`}
                      >
                        {job.title}
                      </button>
                      <p className="text-xs text-slate-400">{job.department ?? '—'}</p>
                    </td>
                    <td className="px-4 py-3 text-slate-600">{job.employment_type}</td>
                    <td className="px-4 py-3 text-slate-600">{job.closes_at ?? '—'}</td>
                    <td className="px-4 py-3">
                      <Badge
                        tone={
                          job.status === 'Open'
                            ? 'green'
                            : job.status === 'Closed'
                              ? 'amber'
                              : 'slate'
                        }
                      >
                        {job.status}
                      </Badge>
                    </td>
                    <td className="px-4 py-3">
                      <div className="flex items-center gap-3">
                        <button
                          type="button"
                          onClick={() => startEdit(job)}
                          className="text-xs font-bold text-plum hover:underline"
                        >
                          Edit
                        </button>
                        <button
                          type="button"
                          onClick={() =>
                            confirm(`Delete ${job.title} and its candidates?`) &&
                            deleteJob.mutate(job.id)
                          }
                          className="inline-flex items-center gap-1 text-xs font-bold text-rose-600 hover:underline"
                        >
                          <Trash2 className="h-3.5 w-3.5" /> Delete
                        </button>
                      </div>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </Card>

      <Card className="space-y-4">
        <div>
          <h2 className="text-sm font-bold text-slate-900">Candidates</h2>
          <p className="text-xs text-slate-400">
            Invite by email; the candidate signs in with that email and sees the test.
          </p>
        </div>

        {jobs.data && jobs.data.length > 0 ? (
          <>
            <div className="grid gap-4 sm:grid-cols-[1fr_2fr] sm:items-end">
              <Field label="Vacancy" htmlFor="candidate-job">
                <select
                  id="candidate-job"
                  className="h-11 w-full rounded-lg border border-slate-200 bg-white px-3 text-sm"
                  value={selectedJob}
                  onChange={(event) => setSelectedJob(event.target.value)}
                >
                  {jobs.data.map((job) => (
                    <option key={job.id} value={job.id}>
                      {job.title}
                    </option>
                  ))}
                </select>
              </Field>
              <p className="text-xs text-slate-400">
                Tip: attach a recruitment test under <strong>Examinations → CBT builder</strong>.
              </p>
            </div>

            <div className="grid gap-4 rounded-xl border border-slate-200 p-4 sm:grid-cols-3">
              <Field label="Full name" htmlFor="invite-name">
                <Input
                  id="invite-name"
                  value={invite.full_name}
                  onChange={(event) => setInvite({ ...invite, full_name: event.target.value })}
                  placeholder="Adeola Okafor"
                />
              </Field>
              <Field label="Email" htmlFor="invite-email">
                <Input
                  id="invite-email"
                  type="email"
                  value={invite.email}
                  onChange={(event) => setInvite({ ...invite, email: event.target.value })}
                  placeholder="candidate@example.com"
                />
              </Field>
              <Field label="Phone" htmlFor="invite-phone">
                <Input
                  id="invite-phone"
                  value={invite.phone}
                  onChange={(event) => setInvite({ ...invite, phone: event.target.value })}
                  placeholder="0803 000 0000"
                />
              </Field>
              <div className="sm:col-span-3">
                <Button
                  onClick={() => inviteCandidate.mutate()}
                  loading={inviteCandidate.isPending}
                  disabled={!invite.full_name.trim() || !invite.email.trim()}
                >
                  <UserPlus className="h-4 w-4" /> Invite candidate
                </Button>
              </div>
            </div>

            {applicants.isLoading ? (
              <div className="flex items-center gap-3 text-sm text-slate-500">
                <Spinner /> Loading candidates…
              </div>
            ) : (applicants.data ?? []).length === 0 ? (
              <p className="rounded-xl border border-dashed border-slate-200 px-4 py-6 text-center text-sm text-slate-500">
                No candidates yet for this vacancy.
              </p>
            ) : (
              <div className="overflow-x-auto rounded-xl border border-slate-200">
                <table className="w-full min-w-[680px] text-left text-sm">
                  <thead className="bg-slate-50 text-xs uppercase tracking-wide text-slate-400">
                    <tr>
                      <th className="px-4 py-2 font-bold">Candidate</th>
                      <th className="px-4 py-2 font-bold">Test</th>
                      <th className="px-4 py-2 font-bold">Stage</th>
                      <th className="px-4 py-2 font-bold">Invited</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-slate-100">
                    {(applicants.data ?? []).map((applicant) => {
                      const attempt = bestAttempt(applicant);
                      return (
                        <tr key={applicant.id}>
                          <td className="px-4 py-3">
                            <p className="font-semibold text-slate-900">{applicant.full_name}</p>
                            <p className="text-xs text-slate-400">{applicant.email}</p>
                            {applicant.phone && (
                              <p className="text-xs text-slate-400">{applicant.phone}</p>
                            )}
                          </td>
                          <td className="px-4 py-3">
                            {attempt ? (
                              <span className="font-bold tabular-nums text-plum">
                                {attempt.score ?? 0} / {attempt.total ?? 0}
                              </span>
                            ) : (
                              <span className="text-xs text-slate-400">Not taken</span>
                            )}
                          </td>
                          <td className="px-4 py-3">
                            <select
                              className="h-9 rounded-lg border border-slate-200 bg-white px-2 text-xs font-bold"
                              value={applicant.status}
                              onChange={(event) =>
                                updateStatus.mutate({
                                  id: applicant.id,
                                  status: event.target.value,
                                })
                              }
                            >
                              {CANDIDATE_STATUSES.map((status) => (
                                <option key={status} value={status}>
                                  {STATUS_LABELS[status]}
                                </option>
                              ))}
                            </select>
                          </td>
                          <td className="px-4 py-3 text-xs text-slate-500">
                            {new Date(applicant.created_at).toLocaleDateString()}
                          </td>
                        </tr>
                      );
                    })}
                  </tbody>
                </table>
              </div>
            )}
          </>
        ) : (
          <p className="text-sm text-slate-500">
            Create a vacancy first, then you can invite candidates.
          </p>
        )}
      </Card>
    </div>
  );
}
