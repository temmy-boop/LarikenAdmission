export type FieldType = 'text' | 'email' | 'tel' | 'date' | 'select' | 'textarea' | 'number';

export interface FieldDef {
  key: string;
  label: string;
  type?: FieldType;
  required?: boolean;
  options?: readonly string[];
  placeholder?: string;
  span?: 1 | 2;
  hint?: string;
}

export interface FieldGroup {
  title: string;
  description?: string;
  fields: FieldDef[];
}

export const CLASS_OPTIONS = ['JSS 1', 'JSS 2', 'JSS 3', 'SSS 1', 'SSS 2', 'SSS 3'] as const;
export const RATING_OPTIONS = ['Very Good', 'Good', 'Average', 'Barely Average'] as const;
export const SPONSOR_OPTIONS = ['Father', 'Mother', 'Both', 'Other'] as const;

export const ADMISSION_GROUPS: FieldGroup[] = [
  {
    title: 'Admission details',
    description: 'Choose the class the child is applying for and, if you wish, a preferred centre.',
    fields: [
      {
        key: 'proposed_class',
        label: 'Class applying for',
        type: 'select',
        options: CLASS_OPTIONS,
        required: true,
        hint: 'This is the class the child would join if admitted.',
      },
      {
        key: 'exam_centre',
        label: 'Preferred examination centre',
        type: 'select',
        hint: 'Centres are published by the school.',
      },
    ],
  },
];

export const PERSONAL_GROUPS: FieldGroup[] = [
  {
    title: 'Personal data',
    fields: [
      { key: 'surname', label: 'Surname', required: true },
      { key: 'first_name', label: 'First name', required: true },
      { key: 'middle_name', label: 'Other name' },
      { key: 'gender', label: 'Gender', type: 'select', options: ['Male', 'Female'], required: true },
      { key: 'date_of_birth', label: 'Date of birth', type: 'date', required: true },
      { key: 'place_of_birth', label: 'Place of birth' },
      { key: 'nationality', label: 'Nationality', placeholder: 'Nigerian' },
      { key: 'religion', label: 'Religion' },
      { key: 'state_of_origin', label: 'State of origin' },
      { key: 'lga', label: 'Local government of origin' },
      {
        key: 'phone',
        label: 'Mobile number',
        type: 'tel',
        required: true,
        hint: 'Use a number that is on WhatsApp — we send application and admission updates there.',
      },
      { key: 'address', label: 'Residential address', span: 2 },
      { key: 'sibling_in_college', label: 'Brother / sister presently in the college' },
    ],
  },
];

export const FAMILY_GROUPS: FieldGroup[] = [
  {
    title: 'Mother',
    fields: [
      { key: 'mother_title', label: 'Title' },
      { key: 'mother_name', label: 'Full name (no initials)' },
      { key: 'mother_phone', label: 'Mobile number', type: 'tel' },
      { key: 'mother_email', label: 'Email address', type: 'email' },
      { key: 'mother_occupation', label: 'Occupation' },
      { key: 'mother_employer', label: 'Employer' },
    ],
  },
  {
    title: 'Father',
    fields: [
      { key: 'father_title', label: 'Title' },
      { key: 'father_name', label: 'Full name (no initials)' },
      { key: 'father_phone', label: 'Mobile number', type: 'tel' },
      { key: 'father_email', label: 'Email address', type: 'email' },
      { key: 'father_occupation', label: 'Occupation' },
      { key: 'father_employer', label: 'Employer' },
    ],
  },
];

export const SCHOOL_GROUPS: FieldGroup[] = [
  {
    title: 'Previous school',
    fields: [
      { key: 'principal_contact', label: 'Email / phone of last head teacher', span: 2 },
      { key: 'awards', label: 'Exceptional awards won', type: 'textarea', span: 2 },
      { key: 'favourite_subject', label: 'Subject the child enjoys most' },
      {
        key: 'academic_rating',
        label: "Parent's academic rating",
        type: 'select',
        options: RATING_OPTIONS,
      },
      { key: 'suspension_details', label: 'Suspension / expulsion history', type: 'textarea', span: 2 },
    ],
  },
];

export const DECLARATION_GROUPS: FieldGroup[] = [
  {
    title: 'Declaration',
    description:
      'I confirm the information above is true. Providing false information may lead to withdrawal of admission.',
    fields: [
      { key: 'declaration_name', label: 'Type your full name as signature', required: true, span: 2 },
      { key: 'sponsor', label: "Who sponsors the child's education?", type: 'select', options: SPONSOR_OPTIONS },
      { key: 'sponsor_other', label: 'If other, specify' },
    ],
  },
];
