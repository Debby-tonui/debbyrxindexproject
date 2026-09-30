<script>
    import { onMount } from 'svelte';
    import { supabase } from '$lib/supabaseClient';
    import { db } from '$lib/db';
    import { syncStatus, refreshPendingCount } from '$lib/syncStatus.svelte.js';

    let { children } = $props();
    let authReady = $state(false);
    let session = $state(null);
    let userRole = $state(null);
    let email = $state('');
    let password = $state('');
    let authError = $state('');
    let signingIn = $state(false);

    function isAuthorizedRole(role) {
        return role === 'nurse' || role === 'admin';
    }

    function clearLocalHealthData() {
        db.students.clear();
        db.prescriptions.clear();
        db.syncQueue.clear();
        refreshPendingCount(db);
    }

    function applySession(nextSession) {
        session = nextSession;
        userRole = nextSession?.user?.app_metadata?.role ?? null;
        if (!isAuthorizedRole(userRole)) clearLocalHealthData();
    }

    async function handleSignIn(event) {
        event.preventDefault();
        if (!supabase) return;

        signingIn = true;
        authError = '';
        const { data, error } = await supabase.auth.signInWithPassword({
            email: email.trim(),
            password
        });
        if (error) {
            authError = error.message;
        } else {
            applySession(data.session);
        }
        signingIn = false;
    }

    async function handleSignOut() {
        if (!supabase) return;
        await supabase.auth.signOut();
        clearLocalHealthData();
        applySession(null);
    }

    async function processSyncQueue() {
        // Only attempt sync if the browser detects an active connection
        if (!navigator.onLine || !supabase || !isAuthorizedRole(userRole)) return;

        try {
            const queue = await db.syncQueue.toArray();
            await refreshPendingCount(db);
            if (queue.length === 0) return; // Nothing to sync

            console.log(`Starting background sync for ${queue.length} items...`);
            syncStatus.syncing = true;

            for (const item of queue) {
                let error = null;

                if (item.operation === 'INSERT_STUDENT') {
                    const { error: sbError } = await supabase.from('students').insert([item.payload]);
                    error = sbError;
                } else if (item.operation === 'INSERT_PRESCRIPTION') {
                    const { error: sbError } = await supabase.from('prescriptions').insert([item.payload]);
                    error = sbError;
                } else if (item.operation === 'DISPENSE_MEDS') {
                    const { logs, updates } = item.payload;
                    const { error: logError } = await supabase.from('dispense_logs').insert(logs);

                    // A duplicate log insert isn't fatal (already synced); anything else stops the update step
                    if (logError && logError.code !== '23505') {
                        error = logError;
                    } else {
                        let updateError = null;
                        for (const u of updates) {
                            const { error: upErr } = await supabase
                                .from('prescriptions')
                                .update({ next_dose_due: u.next_dose_due })
                                .eq('id', u.id);
                            if (upErr) updateError = upErr;
                        }
                        error = updateError;
                    }
                }

                // If successful (or if the record already exists), remove it from the local queue
                if (!error || error.code === '23505') { // 23505 is PostgreSQL unique violation (already synced)
                    await db.syncQueue.delete(item.id);
                    await refreshPendingCount(db);
                    console.log(`Successfully synced and cleared item ${item.id}`);
                } else {
                    console.error(`Failed to sync item ${item.id}:`, error);
                }
            }
        } catch (err) {
            console.error("Critical error in Sync Engine:", err);
        } finally {
            syncStatus.syncing = false;
        }
    }

    onMount(() => {
        if (!supabase) {
            authReady = true;
            return;
        }

        const { data: { subscription } } = supabase.auth.onAuthStateChange((_event, nextSession) => {
            applySession(nextSession);
        });

        supabase.auth.getSession().then(({ data: { session: currentSession } }) => {
            applySession(currentSession);
            authReady = true;
            if (isAuthorizedRole(userRole)) processSyncQueue();
        });

        // Reflect whatever is already queued before we even attempt a sync
        refreshPendingCount(db);

        // Listen for the browser's native 'online' event
        window.addEventListener('online', processSyncQueue);

        return () => {
            window.removeEventListener('online', processSyncQueue);
            subscription.unsubscribe();
        };
    });
</script>

{#if !authReady}
    <main class="min-h-screen grid place-items-center bg-rx-cream text-rx-green" aria-live="polite">
        <p class="font-sans">Checking access...</p>
    </main>
{:else if !supabase}
    <main class="min-h-screen grid place-items-center bg-rx-cream px-6 text-rx-green">
        <p class="font-sans">Authentication is unavailable. Check the Supabase configuration.</p>
    </main>
{:else if !session}
    <main class="min-h-screen grid place-items-center bg-rx-cream px-6 py-12 text-rx-green">
        <form class="w-full max-w-sm space-y-5" onsubmit={handleSignIn}>
            <div class="space-y-2">
                <h1 class="font-display text-3xl font-bold">Staff sign in</h1>
                <p class="font-sans text-sm text-rx-green/70">Use your authorized staff account.</p>
            </div>
            <label class="block space-y-1 font-sans text-sm">
                <span>Email</span>
                <input class="w-full rounded border border-rx-green/20 bg-white px-3 py-2" type="email" bind:value={email} autocomplete="username" required />
            </label>
            <label class="block space-y-1 font-sans text-sm">
                <span>Password</span>
                <input class="w-full rounded border border-rx-green/20 bg-white px-3 py-2" type="password" bind:value={password} autocomplete="current-password" required />
            </label>
            {#if authError}
                <p class="font-sans text-sm text-red-700" role="alert">{authError}</p>
            {/if}
            <button class="w-full rounded bg-rx-green px-4 py-2 font-sans font-semibold text-white disabled:opacity-60" type="submit" disabled={signingIn}>
                {signingIn ? 'Signing in...' : 'Sign in'}
            </button>
        </form>
    </main>
{:else if !isAuthorizedRole(userRole)}
    <main class="min-h-screen grid place-items-center bg-rx-cream px-6 py-12 text-rx-green">
        <section class="w-full max-w-sm space-y-4">
            <h1 class="font-display text-2xl font-bold">Access not authorized</h1>
            <p class="font-sans text-sm text-rx-green/70">This account does not have an approved nursing or administrator role.</p>
            <button class="rounded border border-rx-green/30 px-4 py-2 font-sans" onclick={handleSignOut}>Sign out</button>
        </section>
    </main>
{:else}
    {@render children()}
{/if}
