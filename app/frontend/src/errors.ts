// The text of an error of the backend, as a sentence for the user.
export function messageOf(error: unknown) {
  const text = error instanceof Error ? error.message : String(error);
  return text.charAt(0).toUpperCase() + text.slice(1);
}
