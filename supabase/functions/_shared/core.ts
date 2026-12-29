// ============================================
// CORE — Shared utilities for all Edge Functions
// ============================================

// ============================================
// VALIDATION HELPERS
// ============================================

export class ValidationError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'ValidationError';
  }
}

export function validateRequired(
  value: unknown,
  fieldName: string,
  minLength = 1,
): string {
  if (typeof value !== 'string') {
    throw new ValidationError(`${fieldName} must be a string`);
  }
  const trimmed = value.trim();
  if (trimmed.length < minLength) {
    throw new ValidationError(
      `${fieldName} is required (minimum ${minLength} characters)`,
    );
  }
  return trimmed;
}

export function validateOptionalString(
  value: unknown,
  fieldName: string,
  maxLength = 2000,
): string | null {
  if (value === null || value === undefined) return null;
  if (typeof value !== 'string') {
    throw new ValidationError(`${fieldName} must be a string`);
  }
  const trimmed = value.trim();
  if (trimmed.length === 0) return null;
  if (trimmed.length > maxLength) {
    throw new ValidationError(
      `${fieldName} must be at most ${maxLength} characters`,
    );
  }
  return trimmed;
}

export function validateStringArray(
  value: unknown,
  fieldName: string,
  maxItems = 20,
  maxItemLength = 200,
): string[] {
  if (value === null || value === undefined) return [];
  if (!Array.isArray(value)) {
    throw new ValidationError(`${fieldName} must be an array`);
  }
  if (value.length > maxItems) {
    throw new ValidationError(
      `${fieldName} can have at most ${maxItems} items`,
    );
  }
  return value
    .filter((v): v is string => typeof v === 'string')
    .map((v) => v.trim())
    .filter((v) => v.length > 0 && v.length <= maxItemLength);
}

// ============================================
// SAFE JSON PARSING
// ============================================

export function safeJsonParse<T = unknown>(text: string): T {
  if (!text || typeof text !== 'string') {
    throw new Error('safeJsonParse: input is empty');
  }

  let cleaned = text.trim();

  const fenced = cleaned.match(/```(?:json)?\s*([\s\S]*?)```/);
  if (fenced) {
    cleaned = fenced[1].trim();
  }

  try {
    return JSON.parse(cleaned) as T;
  } catch {
    cleaned = cleaned.replace(/,\s*([}\]])/g, '$1');
    try {
      return JSON.parse(cleaned) as T;
    } catch (err) {
      throw new Error(
        `safeJsonParse: failed after cleanup. ` +
          `First 200 chars: ${cleaned.slice(0, 200)}. ` +
          `Error: ${(err as Error).message}`,
      );
    }
  }
}

// ============================================
// UTILITIES
// ============================================

export function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

export function truncate(text: string, maxLen = 200): string {
  if (!text) return '';
  if (text.length <= maxLen) return text;
  return text.slice(0, maxLen) + '...';
}

// ============================================
// ERROR HANDLING
// ============================================

export class AppError extends Error {
  constructor(
    message: string,
    public code: string = 'APP_ERROR',
    public statusCode = 500,
    public details?: Record<string, unknown>,
  ) {
    super(message);
    this.name = 'AppError';
  }
}

export function toAppError(err: unknown): AppError {
  if (err instanceof AppError) return err;
  if (err instanceof ValidationError) {
    return new AppError(err.message, 'VALIDATION_ERROR', 400);
  }
  if (err instanceof Error) {
    return new AppError(err.message, 'INTERNAL_ERROR', 500);
  }
  return new AppError('Unknown error occurred', 'UNKNOWN_ERROR', 500);
}