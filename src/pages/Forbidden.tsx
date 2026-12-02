import { Link } from 'react-router-dom';
import { ShieldAlert } from 'lucide-react';

export default function Forbidden() {
  return (
    <div className="flex min-h-[60vh] flex-col items-center justify-center text-center">
      <span className="flex h-14 w-14 items-center justify-center rounded-2xl bg-rose-100 text-rose-600">
        <ShieldAlert className="h-7 w-7" />
      </span>
      <h1 className="mt-4 text-xl font-black text-slate-900">You do not have access</h1>
      <p className="mt-2 max-w-sm text-sm text-slate-500">
        This area is restricted to school staff. If you believe this is a mistake, contact the
        administrator.
      </p>
      <Link
        to="/dashboard"
        className="mt-6 rounded-lg bg-navy px-5 py-2.5 text-sm font-bold text-white"
      >
        Back to my dashboard
      </Link>
    </div>
  );
}
