import { Link } from 'react-router-dom';

export default function NotFound() {
  return (
    <div className="flex min-h-[60vh] flex-col items-center justify-center text-center">
      <p className="text-6xl font-black text-slate-200">404</p>
      <h1 className="mt-2 text-xl font-black text-slate-900">Page not found</h1>
      <p className="mt-2 max-w-sm text-sm text-slate-500">
        The page you are looking for does not exist or has moved.
      </p>
      <Link to="/" className="mt-6 rounded-lg bg-plum px-5 py-2.5 text-sm font-bold text-white">
        Go home
      </Link>
    </div>
  );
}
