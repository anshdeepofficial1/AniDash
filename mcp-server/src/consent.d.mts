export interface ConsentScopeItem {
  scope: string;
  label: string;
  isWrite: boolean;
  requested?: boolean;
}

export function consentPage(
  params: {
    clientName: string;
    redirectUri: string;
    scopeItems?: ConsentScopeItem[];
    scopeLabels?: string[];
    ticket: string;
  },
  env: {
    SUPABASE_URL?: string;
    SUPABASE_PUBLISHABLE_KEY?: string;
    SUPABASE_ANON_KEY?: string;
  },
): Response;
