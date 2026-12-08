export type UserRole =
  | 'SUPER_ADMIN'
  | 'ADMIN'
  | 'REGISTRAR'
  | 'EXAM_OFFICER'
  | 'FINANCE'
  | 'PARENT'
  | 'APPLICANT'
  | 'STUDENT';

export type SessionStatus = 'DRAFT' | 'OPEN' | 'CLOSED' | 'LOCKED';

export interface Profile {
  id: string;
  full_name: string | null;
  phone: string | null;
  role: UserRole;
  is_active: boolean;
}

export interface AdmissionSession {
  id: string;
  name: string;
  status: SessionStatus;
  application_fee: number;
  admission_fee: number;
  pin_price: number;
  pin_required: boolean;
  form_prefix: string;
  opens_at: string | null;
  closes_at: string | null;
  exam_date: string | null;
  results_published: boolean;
}

export interface SchoolSettings {
  id: number;
  school_name: string;
  short_name: string | null;
  address: string | null;
  phone: string | null;
  email: string | null;
  website: string | null;
  logo_url: string | null;
  primary_color: string;
  accent_color: string;
  registrar_name: string | null;
  registrar_title: string | null;
}

export interface PortalState {
  id: number;
  current_session_id: string | null;
  admissions_open: boolean;
}
