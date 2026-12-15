/** Start copying inside the user's click. Never reject or wait before native share. */
export function beginBroadcastCopy(write: () => Promise<void>, fallback: () => boolean): Promise<boolean> {
  try {
    return Promise.resolve(write()).then(() => true, () => false);
  } catch {
    // Only use legacy copy synchronously, while the click still has user activation.
    try { return Promise.resolve(fallback()); } catch { return Promise.resolve(false); }
  }
}

/** Best effort for browsers without Clipboard API, or an explicit manual retry. */
export function legacyBroadcastCopy(text: string, doc: Document = document): boolean {
  let field: HTMLTextAreaElement | undefined;
  let previous: HTMLElement | null = null;
  try {
    previous = doc.activeElement as HTMLElement | null;
    field = doc.createElement('textarea');
    field.value = text;
    field.readOnly = true;
    field.setAttribute('aria-label', 'Teks BC sementara');
    Object.assign(field.style, {position:'fixed', left:'0', top:'0', opacity:'0', pointerEvents:'none'});
    doc.body.appendChild(field);
    field.focus({preventScroll:true});
    field.select();
    field.setSelectionRange(0, field.value.length);
    return typeof doc.execCommand === 'function' && doc.execCommand('copy');
  } catch { return false; }
  finally {
    try { field?.remove(); } catch {/* best effort */}
    try { previous?.focus({preventScroll:true}); } catch {/* best effort */}
  }
}
