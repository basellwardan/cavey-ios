# Cavey

The iPhone app for the Cavey study zone and gaming lounge. Members see how much study and gaming time they have left. Admins add hours and start or stop the clock.

Native SwiftUI with Apple's Liquid Glass. Requires iOS 26 or later.

## How it fits together

- `Sources/Core`: phone numbers, time, and the Supabase client. No UI, tested with `swift test`.
- `Sources/Features`: opening animation, sign-in, home, admin dashboard.
- `supabase/schema.sql`: the whole database. Paste it into the Supabase SQL editor once.
- `supabase/functions/create-member`: creates logins. Only an admin can call it.
- `Sources/Core/Backend.swift`: the Supabase project URL and publishable key.

Members never touch tables directly. The app calls database functions, and only accounts marked as admin can create members or change hours. Members cannot create their own account.

## Supabase setup

1. Run `supabase/schema.sql` in the SQL editor.
2. In Authentication, Sign In / Providers: turn **Allow new users to sign up** off. Leave **Confirm email** on.
3. Deploy `supabase/functions/create-member/index.ts` as an Edge Function named `create-member`, with the legacy JWT check off (the function checks the caller itself).
4. Put the project URL and publishable key in `Backend.swift`.
5. First admin: in Authentication, Users, add a user with the email `963900000000@phone.cavey.invalid` (your number) and a password, then run in the SQL editor: `select private.make_admin('963900000000');`

## Build

Every push to `main` builds the unsigned `Cavey.ipa` on GitHub Actions (the **Cavey-ipa** artifact), runs the tests, and takes screenshots. Install the IPA with [Sideloadly](https://sideloadly.io) using your Apple ID. With a free Apple ID it has to be re-signed every 7 days.
