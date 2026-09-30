// Shared, reactive sync status. Imported by the sync engine (+layout.svelte)
// to report state, and by the UI (+page.svelte) to display it — so there is
// exactly one source of truth instead of two components guessing at it.

export const syncStatus = $state({
  online: true,
  pending: 0,
  syncing: false
});

if (typeof window !== 'undefined') {
  syncStatus.online = navigator.onLine;
  window.addEventListener('online', () => { syncStatus.online = true; });
  window.addEventListener('offline', () => { syncStatus.online = false; });
}

// Call this any time an item is added to or removed from db.syncQueue
// so the indicator reflects reality without waiting for the next sync pass.
export async function refreshPendingCount(db) {
  try {
    syncStatus.pending = await db.syncQueue.count();
  } catch (error) {
    console.error('Failed to count pending sync items:', error);
  }
}
