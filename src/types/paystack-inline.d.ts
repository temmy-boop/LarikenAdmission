declare module '@paystack/inline-js' {
  export interface PaystackTransaction {
    reference: string;
    status?: string;
    trans?: string;
    message?: string;
  }

  export interface PaystackOptions {
    key: string;
    email: string;
    amount: number;
    reference?: string;
    currency?: string;
    firstname?: string;
    lastname?: string;
    phone?: string;
    metadata?: Record<string, unknown>;
    onSuccess?: (transaction: PaystackTransaction) => void;
    onCancel?: () => void;
    onError?: (error: unknown) => void;
  }

  export default class PaystackPop {
    constructor();
    newTransaction(options: PaystackOptions): void;
    resumeTransaction(accessCode: string, options?: Partial<PaystackOptions>): void;
  }
}
