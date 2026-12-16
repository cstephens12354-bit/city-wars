# City Wars online backend setup

The Android app can run in local demo mode without any external service. The online shared city uses Supabase for accounts, server-authoritative War Bucks, land ownership, businesses, attacks, and city news.

## Create a free Supabase project

1. Open https://supabase.com/dashboard and create a new project.
2. Choose the **Free** plan. Do not enable a paid add-on or upgrade the project for this test.
3. Choose a European region for lower latency from the UK.
4. Wait for the database to finish provisioning.

## Apply the game database

1. Open the new project in Supabase.
2. Open **SQL Editor** and create a new query.
3. Copy the complete contents of `supabase/migrations/0001_city_wars.sql` from this repository.
4. Run the query once and check that it completes without an error.

This creates the 50 × 50 shared land grid, player profiles, business and transaction tables, city event feed, account-creation trigger, row-level security policies, and the server-side RPC functions used by the app.

Do not run this migration a second time after it has succeeded unless it has first been converted into an explicit upgrade migration. The current file is the initial database setup.

## Connect the Android app

1. In Supabase, open **Project Settings → API** (the API keys section).
2. Copy the **Project URL**.
3. Copy the **Publishable key** or legacy **anon** key.
4. In City Wars, open **ONLINE**.
5. Paste the URL and public key, then choose **SAVE**.
6. Create an account with a unique username, email address and password.
7. If email confirmation is enabled, confirm the email and then sign in.

**Never put the Supabase service_role or secret key into the Android app.** Only the public publishable/anon key belongs in the client; user sessions are used for all game actions.

## Multiplayer test

Install the same APK on two Android devices (or use two separate app installs). Create a different account on each device. Sign both into the same Supabase project. Build a business on one account, then use **REFRESH CITY** on the other account to see it appear. The app automatically refreshes shared city state periodically.

## What remains local vs online

- Without Supabase settings, the game runs in local demo mode with local saving and AI rival businesses.
- With a Supabase account, wallet, land, businesses, upgrades, insurance, security and attacks are validated by database functions.
- The shared city news and leaderboard are loaded from the database.
- The current prototype refreshes online city state periodically; live push updates are not yet implemented.

## Security and costs

- Keep the Supabase project on the Free plan for testing. Do not add a payment method or upgrade for this prototype.
- Never commit project credentials, user passwords, service_role keys, release signing keys or keystores.
- If you later choose to publish City Wars, create a separate production project and review the database policies, privacy notice and account deletion flow first.
